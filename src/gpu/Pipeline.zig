//! The whole developing chain on the device: normalise, white balance, demosaic (or superpixels
//! for a picture of half the size or less), the part asked for at its size, input colour, AgX,
//! and optionally the quantisation to output samples. The same stages as `kernels.develop` on the
//! CPU (which it is tested against), the picture staying on the device from the raw samples to
//! the result.
//!
//! The first half of the chain (up to the scaled part: the base) is what no edit changes; the
//! last one made stays in device memory, so developing the same view again with other options
//! runs only the second half.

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
pub const View = kernels.develop.View;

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
superpixel: Kernel,
scale: Kernel,
input_color: Kernel,
agx: Kernel,
quantize: Kernel,
/// The last base made, kept for the next develop of the same view of the same image.
cached: ?Base = null,

/// A base on the device: linear camera RGB, `width × height` pixels.
const Base = struct {
    image: u64,
    view: kernels.develop.Resolved,
    buffer: Buffer,

    fn pixels(b: Base) u32 {
        return b.view.width * b.view.height;
    }
};

/// Makes the pipelines of every stage; they are used for any number of pictures.
pub fn init(c: *Context) Context.Error!Pipeline {
    const spirv = kernels.spirv;
    var normalize = try Kernel.init(c, spirv.normalize, .{ .buffers = 3, .push_bytes = @sizeOf(kernels.prepare.Push) });
    errdefer normalize.deinit(c);
    var white_balance = try Kernel.init(c, spirv.white_balance, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.white_balance.Push) });
    errdefer white_balance.deinit(c);
    var demosaic = try Kernel.init(c, spirv.demosaic, .{ .buffers = 8, .push_bytes = @sizeOf(kernels.demosaic.Push) });
    errdefer demosaic.deinit(c);
    var superpixel = try Kernel.init(c, spirv.superpixel, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.demosaic.SuperpixelPush) });
    errdefer superpixel.deinit(c);
    var scale = try Kernel.init(c, spirv.scale, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.scale.Push) });
    errdefer scale.deinit(c);
    var input_color = try Kernel.init(c, spirv.input_color, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.input_color.Push) });
    errdefer input_color.deinit(c);
    var agx = try Kernel.init(c, spirv.agx, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.agx.Push) });
    errdefer agx.deinit(c);
    var quantize = try Kernel.init(c, spirv.quantize, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.quantize.Push) });
    errdefer quantize.deinit(c);
    return .{
        .context = c,
        .normalize = normalize,
        .white_balance = white_balance,
        .demosaic = demosaic,
        .superpixel = superpixel,
        .scale = scale,
        .input_color = input_color,
        .agx = agx,
        .quantize = quantize,
    };
}

pub fn deinit(p: *Pipeline) void {
    const c = p.context;
    p.forget();
    p.normalize.deinit(c);
    p.white_balance.deinit(c);
    p.demosaic.deinit(c);
    p.superpixel.deinit(c);
    p.scale.deinit(c);
    p.input_color.deinit(c);
    p.agx.deinit(c);
    p.quantize.deinit(c);
    p.* = undefined;
}

/// Frees the kept base (its device memory).
pub fn forget(p: *Pipeline) void {
    if (p.cached) |*b| b.buffer.deinit(p.context);
    p.cached = null;
}

/// What the first half of the chain holds while it runs.
const Work = struct {
    samples: Buffer,
    params: Buffer,
    mosaic: Buffer,
    planes: [6]Buffer,
    made: u8 = 0,
    /// The demosaiced (or superpixel) picture, before the part is cut and scaled.
    picture: ?Buffer = null,

    fn deinit(w: *Work, c: *Context) void {
        if (w.picture) |*b| b.deinit(c);
        var i: usize = w.made;
        while (i > 0) : (i -= 1) w.planes[i - 1].deinit(c);
        w.mosaic.deinit(c);
        w.params.deinit(c);
        w.samples.deinit(c);
    }
};

/// Runs the first half of the chain on `view` of `image`, as far as `last` (at most the
/// demosaic). The mosaic is in `work.mosaic`; from the demosaic on, the picture before the part
/// is cut is in `work.picture`.
fn first(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, r: kernels.develop.Resolved, last: Stage, work: *Work) Error!void {
    const c = p.context;
    const cfa = image.cfa orelse return error.NotMosaic;
    if (!cfa.isBayer()) return error.NotBayer;
    const area = r.developed;
    // Past this the kernels would index beyond their buffers; the caller develops it elsewhere.
    if (area.area() > kernels.gpu_max_pixels) return error.TooLarge;
    const input = try kernels.input_color.derive(image.color, .rec2020, .cat16);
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
    work.picture = null;
    errdefer for (work.planes[0..work.made]) |*b| b.deinit(c);
    if (reaches(last, .demosaic) and !r.half) for (&work.planes) |*b| {
        b.* = try Buffer.init(c, n * 4, .{ .storage_buffer = true }, .device);
        work.made += 1;
    };
    const mosaic: kernels.Mosaic = .{ .width = area.width, .height = area.height, .samples = &.{}, .cfa = mosaic_cfa };
    const pixels: u64 = if (r.half) @as(u64, area.width / 2) * (area.height / 2) else n;
    if (reaches(last, .demosaic)) work.picture = try Buffer.init(c, pixels * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
    errdefer if (work.picture) |*b| b.deinit(c);

    try c.upload(work.samples, 0, raw_bytes);
    try c.upload(work.params, 0, std.mem.sliceAsBytes(inputs.params));

    try p.normalize.bind(c, 0, &.{ work.samples, work.mosaic, work.params });
    try p.white_balance.bind(c, 0, &.{work.mosaic});
    const count: u32 = @intCast(n);
    const groups: [3]u32 = .{ kernels.groupsFor(count), 1, 1 };
    var rec = try c.record();
    errdefer rec.deinit();
    try rec.dispatch(&p.normalize, 0, std.mem.asBytes(&inputs.push), groups);
    if (!reaches(last, .white_balance)) return rec.submit();
    const balance: kernels.white_balance.Push = .{
        .factors = kernels.white_balance.bayerFactors(input.multipliers, mosaic_cfa),
        .width = area.width,
        .height = area.height,
    };
    try rec.dispatch(&p.white_balance, 0, std.mem.asBytes(&balance), groups);
    if (!reaches(last, .demosaic)) return rec.submit();
    if (r.half) {
        try p.superpixel.bind(c, 0, &.{ work.mosaic, work.picture.? });
        const push = kernels.demosaic.SuperpixelPush.init(mosaic);
        try rec.dispatch(&p.superpixel, 0, std.mem.asBytes(&push), .{ kernels.groupsFor(push.out_width * push.out_height), 1, 1 });
    } else {
        const pl = work.planes;
        try p.demosaic.bind(c, 0, &.{ work.mosaic, pl[0], pl[1], pl[2], pl[3], pl[4], pl[5], work.picture.? });
        for (0..kernels.demosaic.Push.passes) |pass| {
            const push = kernels.demosaic.Push.init(mosaic, @intCast(pass));
            try rec.dispatch(&p.demosaic, 0, std.mem.asBytes(&push), groups);
        }
    }
    try rec.submit();
}

/// The base of `view` of `image`: the kept one when it is that, else made (and kept).
fn base(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, view: View) Error!*const Base {
    const r = try view.resolve(image);
    const id = kernels.develop.identity(image);
    if (p.cached) |*b| if (b.image == id and b.view.eql(r)) return b;
    p.forget();
    const c = p.context;
    var work: Work = undefined;
    try p.first(gpa, image, r, .demosaic, &work);
    defer work.deinit(c);

    // The part asked for, at its size; the demosaiced picture itself when that is all of it.
    const area = r.developed;
    const src_width = if (r.half) area.width / 2 else area.width;
    const src_height = if (r.half) area.height / 2 else area.height;
    const push: kernels.scale.Push = .{
        .stride = src_width,
        .x = if (r.half) 0 else r.area.x - area.x,
        .y = if (r.half) 0 else r.area.y - area.y,
        .src_width = if (r.half) src_width else r.area.width,
        .src_height = if (r.half) src_height else r.area.height,
        .width = r.width,
        .height = r.height,
    };
    const whole = push.x == 0 and push.y == 0 and push.src_width == src_width and push.src_height == src_height and
        push.width == src_width and push.height == src_height;
    const buffer = if (whole) blk: {
        const b = work.picture.?;
        work.picture = null; // the base now
        break :blk b;
    } else blk: {
        var b = try Buffer.init(c, @as(u64, push.count()) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
        errdefer b.deinit(c);
        try p.scale.bind(c, 0, &.{ work.picture.?, b });
        try p.scale.dispatch(c, std.mem.asBytes(&push), .{ kernels.groupsFor(push.count()), 1, 1 });
        break :blk b;
    };
    p.cached = .{ .image = id, .view = r, .buffer = buffer };
    return &p.cached.?;
}

/// The second half of the chain on a copy of `b` (it is kept as it is), as far as `last`: the
/// picture in a new device buffer the caller frees.
fn second(p: *Pipeline, image: raw.SensorImage, b: *const Base, options: Options, last: Stage) Error!Buffer {
    const c = p.context;
    const input = try kernels.input_color.derive(image.color, .rec2020, .cat16);
    const count = b.pixels();
    const bytes = @as(u64, count) * @sizeOf(core.Pixel);
    var out = try Buffer.init(c, bytes, .{ .storage_buffer = true }, .device);
    errdefer out.deinit(c);
    try p.input_color.bind(c, 0, &.{out});
    try p.agx.bind(c, 0, &.{out});
    const groups: [3]u32 = .{ kernels.groupsFor(count), 1, 1 };
    var rec = try c.record();
    errdefer rec.deinit();
    rec.copy(b.buffer, 0, out, 0, bytes);
    if (reaches(last, .input_color)) {
        const colour = kernels.input_color.Push.init(input.withExposure(options.ev).kernel(), count);
        try rec.dispatch(&p.input_color, 0, std.mem.asBytes(&colour), groups);
    }
    if (reaches(last, .agx)) {
        const tone: kernels.agx.Push = .{ .count = count };
        try rec.dispatch(&p.agx, 0, std.mem.asBytes(&tone), groups);
    }
    try rec.submit();
    return out;
}

/// The picture developed to sRGB-encoded values in [0, 1], in a new image the caller frees.
pub fn develop(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, options: Options) Error!core.Image {
    return p.developView(gpa, image, .{}, options);
}

/// `develop` of a view: a part of the picture, at a size.
pub fn developView(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, view: View, options: Options) Error!core.Image {
    const b = try p.base(gpa, image, view);
    var out = try p.second(image, b, options, .agx);
    defer out.deinit(p.context);
    var picture = try core.Image.init(gpa, b.view.width, b.view.height);
    errdefer picture.deinit(gpa);
    try p.context.download(out, 0, std.mem.sliceAsBytes(picture.pixels));
    return picture;
}

/// The chain run as far as `last`, and what that stage left (for finding which stage two
/// backends part ways at). Free with `Output.deinit`.
pub fn developUpTo(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, options: Options, last: Stage) Error!Output {
    const c = p.context;
    if (!reaches(last, .demosaic)) {
        const r = try (View{}).resolve(image);
        var work: Work = undefined;
        try p.first(gpa, image, r, last, &work);
        defer work.deinit(c);
        const mosaic = try gpa.alloc(f32, @intCast(r.developed.area()));
        errdefer gpa.free(mosaic);
        try c.download(work.mosaic, 0, std.mem.sliceAsBytes(mosaic));
        return .{ .mosaic = mosaic };
    }
    const b = try p.base(gpa, image, .{});
    var out = try p.second(image, b, options, last);
    defer out.deinit(c);
    var picture = try core.Image.init(gpa, b.view.width, b.view.height);
    errdefer picture.deinit(gpa);
    try c.download(out, 0, std.mem.sliceAsBytes(picture.pixels));
    return .{ .picture = picture };
}

/// The picture developed, turned upright by the image's orientation and quantised on the
/// device: only the samples come back.
pub fn render(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, options: Options, depth: codec.Raster.Depth, channels: codec.Raster.Channels) Error!codec.Raster.Owned {
    return p.renderView(gpa, image, .{}, options, depth, channels);
}

/// `render` of a view (in the sensor's orientation; the result is turned upright).
pub fn renderView(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, view: View, options: Options, depth: codec.Raster.Depth, channels: codec.Raster.Channels) Error!codec.Raster.Owned {
    const c = p.context;
    const b = try p.base(gpa, image, view);
    const width = b.view.width;
    const height = b.view.height;
    var picture = try p.second(image, b, options, .agx);
    defer picture.deinit(c);
    const bits: u32 = if (depth == .@"8") 8 else 16;
    const push = kernels.quantize.Push.init(width, height, image.orientation, bits, @intCast(channels.count()));
    var words = try Buffer.init(c, @as(u64, push.words()) * 4, .{ .storage_buffer = true }, .device);
    defer words.deinit(c);
    try p.quantize.bind(c, 0, &.{ picture, words });
    try p.quantize.dispatch(c, std.mem.asBytes(&push), .{ kernels.groupsFor(push.words()), 1, 1 });

    const size = image.orientation.size(width, height);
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
