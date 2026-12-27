//! The whole developing chain on the device: normalise, white balance, highlight reconstruction
//! (what it needs of the whole picture surveyed on the CPU), denoise (its noise model read on
//! the CPU), demosaic (or superpixels
//! for a picture of half the size or less), the part asked for at its size, input colour, the
//! masks and the stages of the edit, AgX, and optionally the quantisation to output samples. The same stages as `kernels.develop` on the
//! CPU (which it is tested against), the picture staying on the device from the raw samples to
//! the result.
//!
//! The first half of the chain (up to the scaled part: the base) is what no edit changes; the
//! last ones made (`keep`) stay in device memory, so developing the same view again with other
//! options runs only the second half.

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
const kmask = kernels.mask;

/// The most named masks one develop evaluates.
pub const max_named = 64;
/// Bases kept at most.
pub const max_keep = 2;
/// The most post stages (sharpening on the formed picture) one develop runs.
pub const max_post = 16;

/// Which descriptor set of the mask kernels holds which buffers: named mask `n` is evaluated
/// with set `n`; the scratch mask of a stage reads named mask `n` through set `reading + n`, and
/// has `scratch` for its ranges and its refinement.
const Sets = struct {
    const reading = max_named;
    const scratch = 2 * max_named;
    const parts = scratch + 1;
    const refine_scratch = max_named;
    const refines = max_named + 1;
};

pub const Error = Context.Error || kernels.develop.Error;

pub const Options = kernels.develop.Options;
pub const View = kernels.develop.View;

/// The stages of the chain, in order; `developUpTo` stops after one.
pub const Stage = enum { normalize, white_balance, highlights, demosaic, input_color, agx };

/// What a stage leaves: the mosaic (one `f32` per site) up to the highlights, then the picture.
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

fn mark(p: *Pipeline, name: []const u8) void {
    if (p.phases) |ph| ph.mark(name);
}

fn reaches(last: Stage, stage: Stage) bool {
    return @backingInt(last) >= @backingInt(stage);
}

context: *Context,
/// For the CPU's share: the survey of the highlights.
io: std.Io,
normalize: Kernel,
white_balance: Kernel,
highlights: Kernel,
demosaic: Kernel,
/// `kernels.xtrans`, once a photo needed it.
xtrans: ?XTrans = null,
superpixel: Kernel,
/// `kernels.linear`: the raw samples, the picture, the levels.
linear: Kernel,
scale: Kernel,
/// `kernels.lens`: the developed picture, the result, the shading map (`shading_table`).
lens: Kernel,
/// The gains of the shading map of the image last corrected (host memory, filled before each
/// lens correction that reads it).
shading_table: Buffer,
input_color: Kernel,
/// `kernels.agx`: the picture, the output space's table (`output_table`).
agx: Kernel,
/// The table of the output space the last develop was encoded for (host memory; read only
/// when a develop names one).
output_table: Buffer,
/// `kernels.cube`: the picture, the device's cube (`cube_table`, host memory, filled when a
/// develop names one).
cube: Kernel,
cube_table: Buffer,
quantize: Kernel,
/// `kernels.display`.
screen: Kernel,
exposure: Kernel,
mask_part: Kernel,
mask_refine: Kernel,
box: Kernel,
exposure_mask: Kernel,
matrix_mask: Kernel,
/// `kernels.colour_equalizer`: the picture, the mask, every stage's table.
colour_equalizer: Kernel,
/// `kernels.colour_grading`: the picture, the mask.
colour_grading: Kernel,
/// `kernels.black_white`'s mix: the picture, the mask.
bw_mix: Kernel,
/// Its finish on the formed picture: the picture, the mask; set `k` for post stage `k`.
bw_finish: Kernel,
/// `kernels.graduated`: the picture, the mask.
graduated: Kernel,
/// `kernels.vignette`: the picture, the mask.
vignette: Kernel,
/// `kernels.local_contrast`: the picture, its pyramids, the mask.
local_contrast: Kernel,
sharpen: Kernel,
/// Sharpening on the formed picture: set `k` for post stage `k`, `max_post` for the output's.
unsharp: Kernel,
denoise: Kernel,
hot_pixels: Kernel,
false_colour: Kernel,
/// `kernels.chromatic`: the mosaic, the green plane, the result.
chromatic: Kernel,
/// `kernels.fringe`: the picture, a plane of luminances.
fringe: Kernel,
/// `kernels.retouch`: the picture, a spot's box, the rings and segments, the rings' differences.
retouch: Kernel,
/// The last bases made, the newest first, kept for the next develop of the same view of the
/// same image: `keep` of them (the darkroom keeps its preview and its sharp view).
bases: [max_keep]?Base = @splat(null),
keep: u8 = 1,
/// The last image's raw samples on the device, and its highlight survey.
kept_raw: ?Source = null,
surveyed: ?Surveyed = null,
/// The last image's noise model.
noise: ?Noise = null,
/// The last image's capture blur.
blur: ?Blur = null,
/// The last image's lateral chromatic aberration.
lateral: ?Lateral = null,
/// When set, each phase of a develop is marked in it.
phases: ?*core.Phases = null,

/// An image's raw samples and levels on the device.
const Source = struct {
    image: u64,
    samples: Buffer,
    params: Buffer,
};

const Surveyed = struct {
    image: u64,
    method: ?kernels.highlights.Method,
    multipliers: kernels.Multipliers,
    result: ?kernels.highlights.Reconstruction,
};

const Noise = struct {
    image: u64,
    model: ?kernels.denoise.Model,
};

const Blur = struct {
    image: u64,
    radius: ?f32,
};

const Lateral = struct {
    image: u64,
    model: ?kernels.chromatic.Model,
};

/// A base on the device: linear camera RGB, `width × height` pixels.
const Base = struct {
    image: u64,
    view: kernels.develop.Resolved,
    made: kernels.develop.Making.Key,
    buffer: Buffer,

    fn pixels(b: Base) u32 {
        return b.view.width * b.view.height;
    }
};

/// Makes the pipelines of every stage; they are used for any number of pictures.
pub fn init(c: *Context, io: std.Io) Context.Error!Pipeline {
    const spirv = kernels.spirv;
    var normalize = try Kernel.init(c, spirv.normalize, .{ .buffers = 3, .push_bytes = @sizeOf(kernels.prepare.Push) });
    errdefer normalize.deinit(c);
    var white_balance = try Kernel.init(c, spirv.white_balance, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.white_balance.Push) });
    errdefer white_balance.deinit(c);
    var highlights = try Kernel.init(c, spirv.highlights, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.highlights.Push) });
    errdefer highlights.deinit(c);
    var demosaic = try Kernel.init(c, spirv.demosaic, .{ .buffers = 8, .push_bytes = @sizeOf(kernels.demosaic.Push), .group_ns = 8 });
    errdefer demosaic.deinit(c);
    var superpixel = try Kernel.init(c, spirv.superpixel, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.demosaic.SuperpixelPush) });
    errdefer superpixel.deinit(c);
    var linear = try Kernel.init(c, spirv.linear, .{ .buffers = 3, .push_bytes = @sizeOf(kernels.linear.Push) });
    errdefer linear.deinit(c);
    var scale = try Kernel.init(c, spirv.scale, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.scale.Push) });
    errdefer scale.deinit(c);
    var lens = try Kernel.init(c, spirv.lens, .{ .buffers = 3, .push_bytes = @sizeOf(kernels.lens.Push) });
    errdefer lens.deinit(c);
    const shading_bytes = raw.SensorImage.Shading.max_side * raw.SensorImage.Shading.max_side * 3 * @sizeOf(f32);
    var shading_table = try Buffer.init(c, shading_bytes, .{ .storage_buffer = true }, .host);
    errdefer shading_table.deinit(c);
    var input_color = try Kernel.init(c, spirv.input_color, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.input_color.Push), .group_ns = 4 });
    errdefer input_color.deinit(c);
    var agx = try Kernel.init(c, spirv.agx, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.agx.Push) });
    errdefer agx.deinit(c);
    var output_table = try Buffer.init(c, @sizeOf(kernels.output.Table), .{ .storage_buffer = true }, .host);
    errdefer output_table.deinit(c);
    var cube = try Kernel.init(c, spirv.cube, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.cube.Push) });
    errdefer cube.deinit(c);
    var cube_table = try Buffer.init(c, @sizeOf(kernels.cube.Table), .{ .storage_buffer = true }, .host);
    errdefer cube_table.deinit(c);
    var screen = try Kernel.init(c, spirv.display, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.display.Push) });
    errdefer screen.deinit(c);
    var quantize = try Kernel.init(c, spirv.quantize, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.quantize.Push) });
    errdefer quantize.deinit(c);
    var exposure = try Kernel.init(c, spirv.exposure, .{ .buffers = 1, .push_bytes = @sizeOf(kernels.exposure.Push) });
    errdefer exposure.deinit(c);
    var mask_part = try Kernel.init(c, spirv.mask_part, .{ .buffers = 4, .push_bytes = @sizeOf(kmask.PartPush), .sets = Sets.parts });
    errdefer mask_part.deinit(c);
    var mask_refine = try Kernel.init(c, spirv.mask_refine, .{ .buffers = 3, .push_bytes = @sizeOf(kmask.RefinePush), .sets = Sets.refines });
    errdefer mask_refine.deinit(c);
    var box = try Kernel.init(c, spirv.box, .{ .buffers = 2, .push_bytes = @sizeOf(kmask.BoxPush), .sets = 2 });
    errdefer box.deinit(c);
    var exposure_mask = try Kernel.init(c, spirv.exposure_mask, .{ .buffers = 2, .push_bytes = @sizeOf(kmask.ExposurePush) });
    errdefer exposure_mask.deinit(c);
    var matrix_mask = try Kernel.init(c, spirv.matrix_mask, .{ .buffers = 2, .push_bytes = @sizeOf(kmask.MatrixPush) });
    errdefer matrix_mask.deinit(c);
    var colour_equalizer = try Kernel.init(c, spirv.colour_equalizer, .{ .buffers = 3, .push_bytes = @sizeOf(kernels.colour_equalizer.Push) });
    errdefer colour_equalizer.deinit(c);
    var colour_grading = try Kernel.init(c, spirv.colour_grading, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.colour_grading.Push) });
    errdefer colour_grading.deinit(c);
    var bw_mix = try Kernel.init(c, spirv.bw_mix, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.black_white.MixPush) });
    errdefer bw_mix.deinit(c);
    var bw_finish = try Kernel.init(c, spirv.bw_finish, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.black_white.FinishPush), .sets = max_post });
    errdefer bw_finish.deinit(c);
    var graduated = try Kernel.init(c, spirv.graduated, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.graduated.Push) });
    errdefer graduated.deinit(c);
    var vignette = try Kernel.init(c, spirv.vignette, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.vignette.Push) });
    errdefer vignette.deinit(c);
    var local_contrast = try Kernel.init(c, spirv.local_contrast, .{ .buffers = 5, .push_bytes = @sizeOf(kernels.local_contrast.Push) });
    errdefer local_contrast.deinit(c);
    var sharpen = try Kernel.init(c, spirv.sharpen, .{ .buffers = 6, .push_bytes = @sizeOf(kernels.sharpen.Push) });
    errdefer sharpen.deinit(c);
    var unsharp = try Kernel.init(c, spirv.unsharp, .{ .buffers = 7, .push_bytes = @sizeOf(kernels.unsharp.Push), .sets = max_post + 1 });
    errdefer unsharp.deinit(c);
    var denoise = try Kernel.init(c, spirv.denoise, .{ .buffers = 4, .push_bytes = @sizeOf(kernels.denoise.Push), .sets = denoise_sets, .group_ns = 128 });
    errdefer denoise.deinit(c);
    var hot_pixels = try Kernel.init(c, spirv.hot_pixels, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.hot_pixels.Push) });
    errdefer hot_pixels.deinit(c);
    var false_colour = try Kernel.init(c, spirv.false_colour, .{ .buffers = 3, .push_bytes = @sizeOf(kernels.false_colour.Push) });
    errdefer false_colour.deinit(c);
    var chromatic = try Kernel.init(c, spirv.chromatic, .{ .buffers = 3, .push_bytes = @sizeOf(kernels.chromatic.Push) });
    errdefer chromatic.deinit(c);
    var fringe = try Kernel.init(c, spirv.fringe, .{ .buffers = 2, .push_bytes = @sizeOf(kernels.fringe.Push) });
    errdefer fringe.deinit(c);
    var retouch = try Kernel.init(c, spirv.retouch, .{ .buffers = 4, .push_bytes = @sizeOf(kernels.retouch.Push), .group_ns = 16 });
    errdefer retouch.deinit(c);
    return .{
        .context = c,
        .io = io,
        .normalize = normalize,
        .white_balance = white_balance,
        .highlights = highlights,
        .demosaic = demosaic,
        .superpixel = superpixel,
        .linear = linear,
        .scale = scale,
        .lens = lens,
        .shading_table = shading_table,
        .input_color = input_color,
        .agx = agx,
        .output_table = output_table,
        .cube = cube,
        .cube_table = cube_table,
        .quantize = quantize,
        .screen = screen,
        .exposure = exposure,
        .mask_part = mask_part,
        .mask_refine = mask_refine,
        .box = box,
        .exposure_mask = exposure_mask,
        .matrix_mask = matrix_mask,
        .colour_equalizer = colour_equalizer,
        .colour_grading = colour_grading,
        .bw_mix = bw_mix,
        .bw_finish = bw_finish,
        .graduated = graduated,
        .vignette = vignette,
        .local_contrast = local_contrast,
        .sharpen = sharpen,
        .unsharp = unsharp,
        .denoise = denoise,
        .hot_pixels = hot_pixels,
        .false_colour = false_colour,
        .chromatic = chromatic,
        .fringe = fringe,
        .retouch = retouch,
    };
}

/// The denoise kernel's sets: one per `kernels.denoise.Planes`.
const denoise_sets = std.enums.values(kernels.denoise.Planes).len;

pub fn deinit(p: *Pipeline) void {
    const c = p.context;
    p.forget();
    p.normalize.deinit(c);
    p.white_balance.deinit(c);
    p.highlights.deinit(c);
    p.demosaic.deinit(c);
    if (p.xtrans) |*x| x.deinit(c);
    p.superpixel.deinit(c);
    p.linear.deinit(c);
    p.scale.deinit(c);
    p.lens.deinit(c);
    p.shading_table.deinit(c);
    p.input_color.deinit(c);
    p.agx.deinit(c);
    p.output_table.deinit(c);
    p.cube.deinit(c);
    p.cube_table.deinit(c);
    p.quantize.deinit(c);
    p.screen.deinit(c);
    p.exposure.deinit(c);
    p.mask_part.deinit(c);
    p.mask_refine.deinit(c);
    p.box.deinit(c);
    p.exposure_mask.deinit(c);
    p.matrix_mask.deinit(c);
    p.colour_equalizer.deinit(c);
    p.colour_grading.deinit(c);
    p.bw_mix.deinit(c);
    p.bw_finish.deinit(c);
    p.graduated.deinit(c);
    p.vignette.deinit(c);
    p.local_contrast.deinit(c);
    p.sharpen.deinit(c);
    p.unsharp.deinit(c);
    p.denoise.deinit(c);
    p.hot_pixels.deinit(c);
    p.false_colour.deinit(c);
    p.chromatic.deinit(c);
    p.fringe.deinit(c);
    p.retouch.deinit(c);
    p.* = undefined;
}

/// Frees what is kept of the last images: the bases, the raw samples (device memory).
pub fn forget(p: *Pipeline) void {
    p.forgetSource();
    p.surveyed = null;
    p.noise = null;
    p.blur = null;
    p.lateral = null;
    for (&p.bases) |*kept| {
        if (kept.*) |*b| b.buffer.deinit(p.context);
        kept.* = null;
    }
}

/// The newest base kept, if any.
pub fn newest(p: *const Pipeline) ?*const Base {
    return if (p.bases[0]) |*b| b else null;
}

/// What the first half of the chain holds while it runs.
const Work = struct {
    mosaic: Buffer,
    /// The balanced mosaic as it was, which the highlight reconstruction reads.
    copy: ?Buffer = null,
    planes: [6]Buffer,
    made: u8 = 0,
    /// The demosaiced (or superpixel) picture, before the part is cut and scaled.
    picture: ?Buffer = null,
    /// The planes the demosaic's cannot lend: the denoise's half level's, the hot pixels'
    /// for superpixels, the masked denoising's.
    extra: [14]Buffer = undefined,
    extra_made: u8 = 0,

    fn deinit(w: *Work, c: *Context) void {
        for (w.extra[0..w.extra_made]) |*b| b.deinit(c);
        if (w.picture) |*b| b.deinit(c);
        var i: usize = w.made;
        while (i > 0) : (i -= 1) w.planes[i - 1].deinit(c);
        if (w.copy) |*b| b.deinit(c);
        w.mosaic.deinit(c);
    }
};

/// Runs the first half of the chain on `view` of `image`, as far as `last` (at most the
/// demosaic), made as `made` says. The mosaic is in `work.mosaic`; from the demosaic on, the
/// picture before the part is cut is in `work.picture`.
fn first(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, r: kernels.develop.Resolved, made: kernels.develop.Making, last: Stage, work: *Work) Error!void {
    const c = p.context;
    const cfa = image.cfa orelse return p.firstLinear(gpa, image, r, made, last, work);
    if (cfa.cell() == null) return error.NotBayer;
    const six = !cfa.isBayer();
    const area = r.developed;
    // Past this the kernels would index beyond their buffers; the caller develops it elsewhere.
    if (area.area() > c.max_pixels) return error.TooLarge;
    const input = try kernels.input_color.derive(image.color, .rec2020, .cat16);
    const inputs = try kernels.prepare.gpuInputs(gpa, image, area);
    defer gpa.free(inputs.params);
    if (area.width < 2 or area.height < 2) return error.TooSmall;
    const n: u64 = area.area();
    const mosaic_cfa = cfa.shifted(area.x, area.y);

    const xtrans_kernel: ?*XTrans = if (six and reaches(last, .demosaic)) try p.xtransKernel(gpa) else null;
    const denoise_kernel: *Kernel = if (xtrans_kernel) |x| &x.denoise else &p.denoise;
    const src = try p.source(image, inputs.params);
    work.mosaic = try Buffer.init(c, n * 4, .{ .storage_buffer = true }, .device);
    errdefer work.mosaic.deinit(c);
    work.made = 0;
    work.picture = null;
    work.copy = null;
    work.extra_made = 0;
    errdefer for (work.planes[0..work.made]) |*b| b.deinit(c);
    const model: ?kernels.denoise.Model = if (reaches(last, .demosaic) and (made.denoise != null or made.masked.len != 0)) try p.noiseOf(gpa, image) else null;
    const quiet: ?kernels.denoise.Push = if (model) |md| if (made.denoise) |settings| kernels.denoise.Push.init(md, input.multipliers, mosaic_cfa, settings, area.width, area.height, area.x, area.y) else null else null;
    // Masked denoising: each instance's push (null: nothing to take out, the mosaic as it was).
    const masked = model != null and made.masked.len != 0;
    if (made.masked.len > max_masked) return error.TooLarge;
    var pushes: [max_masked]?kernels.denoise.Push = @splat(null);
    if (masked) for (made.masked, pushes[0..made.masked.len]) |q, *push| {
        push.* = kernels.denoise.Push.init(model.?, input.multipliers, mosaic_cfa, q.settings, area.width, area.height, area.x, area.y);
    };
    // Every push has the same levels: the planes are sized by any of them.
    const sizing: ?kernels.denoise.Push = quiet orelse for (pushes) |q| {
        if (q != null) break q;
    } else null;
    const depth: ?kernels.denoise.Depth = if (sizing) |q| kernels.denoise.depthOf(q, r.half) else null;
    // The denoise's full planes are the demosaic's first four (written before the demosaic
    // reads them; the highlights' copy is read before): as large as the denoise needs.
    const plane_floats: u64 = if (depth != null and depth.? != .preview) @max(n, sizing.?.planeLen()) else n;
    if (reaches(last, .demosaic) and !r.half) for (&work.planes) |*b| {
        b.* = try Buffer.init(c, plane_floats * 4, .{ .storage_buffer = true }, .device);
        work.made += 1;
    };
    const rebuild = if (reaches(last, .highlights)) try p.survey(gpa, image, input.multipliers, made.highlights) else null;
    // The demosaic's first plane, written before it is read, holds the copy when there is one.
    if (rebuild != null and work.made == 0) work.copy = try Buffer.init(c, n * 4, .{ .storage_buffer = true }, .device);
    errdefer if (work.copy) |*b| b.deinit(c);
    const mosaic: kernels.Mosaic = .{ .width = area.width, .height = area.height, .samples = &.{}, .cfa = mosaic_cfa };
    const pixels: u64 = if (r.half) @as(u64, area.width / 2) * (area.height / 2) else n;
    if (reaches(last, .demosaic)) work.picture = try Buffer.init(c, pixels * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
    errdefer if (work.picture) |*b| b.deinit(c);
    errdefer for (work.extra[0..work.extra_made]) |*b| b.deinit(c);
    // A preview (superpixels) runs the half level alone: no full planes.
    var full: [4]Buffer = undefined;
    var small: [5]Buffer = undefined;
    if (depth) |dp| {
        for (&full, 0..) |*b, i| b.* = if (dp == .preview) work.mosaic else work.planes[i];
        const half: u64 = if (sizing.?.half()) |h| h.planeLen() else 1;
        for (&small) |*b| b.* = try p.extraBuffer(work, half * 4);
    }

    // The hot sites fixed into the demosaic's first plane (or a plane of their own), then
    // copied back: before anything else reads that plane.
    const hot: ?kernels.hot_pixels.Push = if (!reaches(last, .highlights)) null else if (made.hot_pixels) |settings| kernels.hot_pixels.Push.init(settings, mosaic_cfa, area.width, area.height) else null;
    const hot_out: ?Buffer = if (hot == null) null else if (work.made != 0) work.planes[0] else try p.extraBuffer(work, n * 4);
    // The lateral aberration: the green into the demosaic's first plane, the result into its
    // second (or planes of their own), copied back.
    const lateral: ?kernels.chromatic.Push = if (!reaches(last, .demosaic) or !made.lateral_ca) null else if (try p.lateralOf(gpa, image)) |m| kernels.chromatic.Push.init(m, mosaic_cfa, area.width, area.height, area.x, area.y) else null;
    const lateral_planes: [2]Buffer = if (lateral == null) undefined else if (work.made != 0) .{ work.planes[0], work.planes[1] } else .{ try p.extraBuffer(work, n * 4), try p.extraBuffer(work, n * 4) };

    p.mark("gpu: buffers, highlight survey (CPU)");

    try p.normalize.bind(c, 0, &.{ src.samples, work.mosaic, src.params });
    try p.white_balance.bind(c, 0, &.{work.mosaic});
    const count: u32 = @intCast(n);
    const groups: [3]u32 = .{ kernels.groupsFor(count), 1, 1 };
    // The spots, in order: what each needs kept until the recording ran (freed after it,
    // so declared before it: on an error the recording waits its batches first).
    var spots: ?Spots = null;
    defer if (spots) |*sp| sp.deinit(c, gpa);
    var rec = try c.record();
    errdefer rec.deinit();
    try rec.dispatch(&p.normalize, 0, std.mem.asBytes(&inputs.push), groups);
    if (!reaches(last, .white_balance)) return rec.submit();
    const balance: kernels.white_balance.Push = .init(input.multipliers, mosaic_cfa, area.width, area.height);
    try rec.dispatch(&p.white_balance, 0, std.mem.asBytes(&balance), groups);
    if (hot) |push| {
        try p.hot_pixels.bind(c, 0, &.{ work.mosaic, hot_out.? });
        try rec.dispatch(&p.hot_pixels, 0, std.mem.asBytes(&push), groups);
        try rec.copy(hot_out.?, 0, work.mosaic, 0, n * 4);
    }
    if (rebuild) |rb| {
        const copy = if (work.copy) |b| b else work.planes[0];
        try p.highlights.bind(c, 0, &.{ copy, work.mosaic });
        try rec.copy(work.mosaic, 0, copy, 0, n * 4);
        const push: kernels.highlights.Push = .init(rb, input.multipliers, mosaic_cfa, area.width, area.height);
        try rec.dispatch(&p.highlights, 0, std.mem.asBytes(&push), groups);
    }
    if (!reaches(last, .demosaic)) return rec.submit();
    if (lateral) |push| {
        try p.chromatic.bind(c, 0, &.{ work.mosaic, lateral_planes[0], lateral_planes[1] });
        for ([_]kernels.chromatic.Mode{ .green, .shift }) |mode| {
            const q = push.with(mode);
            try rec.dispatch(&p.chromatic, 0, std.mem.asBytes(&q), groups);
        }
        try rec.copy(lateral_planes[1], 0, work.mosaic, 0, n * 4);
    }
    // What the masked denoising starts from, before any.
    const original: ?Buffer = if (masked) try p.extraBuffer(work, n * 4) else null;
    if (original) |o| try rec.copy(work.mosaic, 0, o, 0, n * 4);
    if (quiet) |q| if (depth) |dp| {
        try p.bindDenoise(denoise_kernel, work.mosaic, full, small);
        try recordDenoise(denoise_kernel, &rec, q, dp);
    };
    if (original) |o| {
        // Its passes bind the denoise and the superpixels to other buffers.
        try rec.submit();
        p.mark("gpu: normalize to denoise");
        const own = try p.extraBuffer(work, n * 4);
        if (depth) |dp| try p.bindDenoise(denoise_kernel, own, if (dp == .preview) @splat(own) else full, small);
        try p.denoiseMasked(gpa, image, r, made, mosaic, o, own, work.mosaic, pushes[0..made.masked.len], depth, work);
        rec = try c.record();
    }
    // The purple fringes' plane of luminances: the demosaic's first (free again after the
    // false colours), or the mosaic for superpixels (read no more once they are made).
    if (r.half and six) {
        const x = xtrans_kernel.?;
        const m = work.mosaic;
        try x.kernel.bind(c, 0, &.{ m, x.table, m, m, m, m, m, work.picture.? });
        const push = try kernels.xtrans.Push.init(mosaic, kernels.xtrans.Push.half_pass);
        try rec.dispatch(&x.kernel, 0, std.mem.asBytes(&push), .{ kernels.groupsFor(push.count()), 1, 1 });
    } else if (r.half) {
        try p.superpixel.bind(c, 0, &.{ work.mosaic, work.picture.? });
        const push = kernels.demosaic.SuperpixelPush.init(mosaic);
        try rec.dispatch(&p.superpixel, 0, std.mem.asBytes(&push), .{ kernels.groupsFor(push.out_width * push.out_height), 1, 1 });
    } else {
        const pl = work.planes;
        if (six) {
            const x = xtrans_kernel.?;
            try x.kernel.bind(c, 0, &.{ work.mosaic, x.table, pl[0], pl[1], pl[2], pl[3], pl[4], work.picture.? });
            for (0..kernels.xtrans.Push.passes) |pass| {
                const push = try kernels.xtrans.Push.init(mosaic, @intCast(pass));
                try rec.dispatch(&x.kernel, 0, std.mem.asBytes(&push), groups);
            }
        } else {
            try p.demosaic.bind(c, 0, &.{ work.mosaic, pl[0], pl[1], pl[2], pl[3], pl[4], pl[5], work.picture.? });
            for (0..kernels.demosaic.Push.passes) |pass| {
                const push = kernels.demosaic.Push.init(mosaic, @intCast(pass));
                try rec.dispatch(&p.demosaic, 0, std.mem.asBytes(&push), groups);
            }
        }
        // The false colours out, the demosaic's first two planes free again.
        try p.recordFalseColours(&rec, made, work.picture.?, pl[0..2].*, area.width, area.height);
    }
    try p.recordFringe(&rec, made, r, work.picture.?, if (r.half) work.mosaic else work.planes[0]);
    if (made.retouch.len != 0) {
        spots = try p.spotsOf(gpa, image, r, made);
        try p.recordSpots(&rec, &spots.?, work.picture.?);
    }
    try rec.submit();
    p.mark("gpu: normalize to demosaic");
}

/// `first` of linear raw (the CPU's `develop.undemosaiced`): there is no mosaic to stop at
/// before the picture. `work.mosaic` is a plane of the picture's size for the passes on it.
fn firstLinear(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, r: kernels.develop.Resolved, made: kernels.develop.Making, last: Stage, work: *Work) Error!void {
    const c = p.context;
    if (!kernels.linear.holds(image) or !reaches(last, .demosaic)) return error.NotMosaic;
    const area = r.developed;
    if (area.area() > c.max_pixels) return error.TooLarge;
    const input = try kernels.input_color.derive(image.color, .rec2020, .cat16);
    if (area.width < 2 or area.height < 2) return error.TooSmall;
    const rebuild = try p.survey(gpa, image, input.multipliers, made.highlights);
    const in = try kernels.linear.inputs(gpa, image, area, input.multipliers, rebuild, r.half);
    defer gpa.free(in.params);
    const src = try p.source(image, in.params);
    const n: u64 = in.push.count();
    const grey = image.isGrey();
    work.mosaic = try Buffer.init(c, if (grey) 4 else n * 4, .{ .storage_buffer = true }, .device);
    errdefer work.mosaic.deinit(c);
    work.made = 0;
    work.picture = null;
    work.copy = null;
    work.extra_made = 0;
    errdefer for (work.extra[0..work.extra_made]) |*b| b.deinit(c);
    work.picture = try Buffer.init(c, n * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
    errdefer work.picture.?.deinit(c);
    const plane: ?Buffer = if (grey or r.half or made.false_colour == .off) null else try p.extraBuffer(work, n * 4);
    p.mark("gpu: buffers, highlight survey (CPU)");

    try p.linear.bind(c, 0, &.{ src.samples, work.picture.?, src.params });
    var spots: ?Spots = null;
    defer if (spots) |*sp| sp.deinit(c, gpa);
    var rec = try c.record();
    errdefer rec.deinit();
    try rec.dispatch(&p.linear, 0, std.mem.asBytes(&in.push), .{ kernels.groupsFor(in.push.count()), 1, 1 });
    if (plane) |b| try p.recordFalseColours(&rec, made, work.picture.?, .{ work.mosaic, b }, in.push.width, in.push.height);
    if (!grey) try p.recordFringe(&rec, made, r, work.picture.?, work.mosaic);
    if (made.retouch.len != 0) {
        spots = try p.spotsOf(gpa, image, r, made);
        try p.recordSpots(&rec, &spots.?, work.picture.?);
    }
    try rec.submit();
    p.mark("gpu: linear raw");
}

/// The false colours taken out of `picture` (demosaiced in full), through two planes of its size.
fn recordFalseColours(p: *Pipeline, rec: *Recording, made: kernels.develop.Making, picture: Buffer, planes: [2]Buffer, width: u32, height: u32) Error!void {
    const fc = kernels.false_colour.Push.init(made.false_colour, width, height) orelse return;
    try p.false_colour.bind(p.context, 0, &.{ picture, planes[0], planes[1] });
    for (0..made.false_colour.passes()) |_| for ([_]kernels.false_colour.Mode{ .differences, .medians }) |mode| {
        const push = fc.with(mode);
        try rec.dispatch(&p.false_colour, 0, std.mem.asBytes(&push), .{ kernels.groupsFor(width * height), 1, 1 });
    };
}

/// The purple fringes taken out of `picture` (of view `r`), through a plane of its size.
fn recordFringe(p: *Pipeline, rec: *Recording, made: kernels.develop.Making, r: kernels.develop.Resolved, picture: Buffer, plane: Buffer) Error!void {
    const div: u32 = if (r.half) 2 else 1;
    const fp = kernels.fringe.Push.init(made.fringe, r.developed.width / div, r.developed.height / div, r.half) orelse return;
    try p.fringe.bind(p.context, 0, &.{ picture, plane });
    for ([_]kernels.fringe.Mode{ .luminance, .fix }) |mode| {
        const push = fp.with(mode);
        try rec.dispatch(&p.fringe, 0, std.mem.asBytes(&push), .{ kernels.groupsFor(push.count), 1, 1 });
    }
}

/// What covering `made`'s spots needs on the picture of view `r`: kept until the recording ran.
fn spotsOf(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, r: kernels.develop.Resolved, made: kernels.develop.Making) Error!Spots {
    const div: u32 = if (r.half) 2 else 1;
    return Spots.init(p.context, gpa, made.retouch, kernels.develop.retouchFrame(image, r), r.developed.width / div, r.developed.height / div);
}

fn recordSpots(p: *Pipeline, rec: *Recording, sp: *const Spots, picture: Buffer) Error!void {
    if (sp.layout.pushes.len == 0) return;
    try p.retouch.bind(p.context, 0, &.{ picture, sp.scratch, sp.geometry, sp.diffs });
    for (sp.layout.pushes) |q| for ([_]kernels.retouch.Pass{ .differences, .fill, .copy }) |pass| {
        const push = q.with(pass);
        if (push.count == 0) continue;
        try rec.dispatchWeighted(&p.retouch, 0, std.mem.asBytes(&push), .{ kernels.groupsFor(push.count), 1, 1 }, kernels.retouch.groupWeight(q, pass));
    };
}

/// The X-Trans demosaic and its filters, on the device, and the denoise of such a mosaic.
const XTrans = struct {
    kernel: Kernel,
    denoise: Kernel,
    table: Buffer,

    fn deinit(x: *XTrans, c: *Context) void {
        x.table.deinit(c);
        x.denoise.deinit(c);
        x.kernel.deinit(c);
    }
};

/// Made for the first photo that needs it.
fn xtransKernel(p: *Pipeline, gpa: Allocator) Error!*XTrans {
    if (p.xtrans) |*x| return x;
    const c = p.context;
    const table = try gpa.create(kernels.xtrans.Table);
    defer gpa.destroy(table);
    kernels.xtrans.fill(table);
    var kernel = try Kernel.init(c, kernels.spirv.xtrans, .{ .buffers = 8, .push_bytes = @sizeOf(kernels.xtrans.Push), .group_ns = 200 });
    errdefer kernel.deinit(c);
    var denoise = try Kernel.init(c, kernels.spirv.denoise_xtrans, .{ .buffers = 4, .push_bytes = @sizeOf(kernels.denoise.Push), .sets = denoise_sets, .group_ns = 540 });
    errdefer denoise.deinit(c);
    var buffer = try Buffer.init(c, @sizeOf(kernels.xtrans.Table), .{ .storage_buffer = true }, .device);
    errdefer buffer.deinit(c);
    try c.upload(buffer, 0, std.mem.sliceAsBytes(table[0..]));
    p.xtrans = .{ .kernel = kernel, .denoise = denoise, .table = buffer };
    p.mark("gpu: x-trans kernel");
    return &p.xtrans.?;
}

/// Retouching's spots on the device: their passes, the buffers they read and write.
const Spots = struct {
    layout: kernels.retouch.Layout,
    geometry: Buffer,
    diffs: Buffer,
    scratch: Buffer,

    fn init(c: *Context, gpa: Allocator, spots: []const kernels.retouch.Spot, frame: kernels.retouch.Frame, width: u32, height: u32) Error!Spots {
        var l = try kernels.retouch.layout(gpa, spots, frame, width, height);
        errdefer l.deinit(gpa);
        var geometry = try Buffer.init(c, @max(l.geometry.len, 1) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .host);
        errdefer geometry.deinit(c);
        @memcpy(geometry.items(core.Pixel)[0..l.geometry.len], l.geometry);
        var diffs = try Buffer.init(c, @max(l.rings, 1) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
        errdefer diffs.deinit(c);
        const scratch = try Buffer.init(c, @as(u64, @max(l.scratch, 1)) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
        return .{ .layout = l, .geometry = geometry, .diffs = diffs, .scratch = scratch };
    }

    fn deinit(s: *Spots, c: *Context, gpa: Allocator) void {
        s.scratch.deinit(c);
        s.diffs.deinit(c);
        s.geometry.deinit(c);
        s.layout.deinit(gpa);
    }
};

/// The most masked denoising one develop runs.
pub const max_masked = 16;

/// Binds the sets of denoise `d` for mosaic `m`, its full level's planes `full` (the mosaic itself
/// for a preview) and its half level's `small`.
fn bindDenoise(p: *Pipeline, d: *Kernel, m: Buffer, full: [4]Buffer, small: [5]Buffer) Error!void {
    const c = p.context;
    const Planes = kernels.denoise.Planes;
    try d.bind(c, @backingInt(Planes.pack_full), &.{ m, full[0], full[0], full[0] });
    try d.bind(c, @backingInt(Planes.full), &.{ full[0], full[1], full[2], full[3] });
    try d.bind(c, @backingInt(Planes.pack_half), &.{ m, small[0], small[0], small[0] });
    try d.bind(c, @backingInt(Planes.down), &.{ full[3], small[4], small[4], small[4] });
    try d.bind(c, @backingInt(Planes.half), &.{ small[0], small[1], small[2], small[3] });
    try d.bind(c, @backingInt(Planes.up), &.{ full[3], small[3], small[4], small[4] });
    try d.bind(c, @backingInt(Planes.unpack), &.{ m, full[0], full[3], full[3] });
    try d.bind(c, @backingInt(Planes.unpack_half), &.{ m, small[0], small[3], small[3] });
}

/// The passes of one denoise, as `bindDenoise` bound them.
fn recordDenoise(d: *Kernel, rec: *Recording, q: kernels.denoise.Push, depth: kernels.denoise.Depth) Error!void {
    const half = q.half();
    for (kernels.denoise.steps(depth)) |st| {
        const push = (if (st.half) half.? else q).with(st.mode);
        try rec.dispatch(d, @backingInt(st.planes), std.mem.asBytes(&push), .{ kernels.groupsFor(push.count), 1, 1 });
    }
}

/// `made.masked` on `mosaic` (the CPU's `develop.denoiseMasked`): each instance denoises
/// `original` in `own` (the denoise bound to it) as `pushes` say, and the mosaic moves
/// towards it by its mask, read on `original`'s superpixels. Runs and waits.
fn denoiseMasked(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, r: kernels.develop.Resolved, made: kernels.develop.Making, mosaic: kernels.Mosaic, original: Buffer, own: Buffer, target: Buffer, pushes: []const ?kernels.denoise.Push, depth: ?kernels.denoise.Depth, work: *Work) Error!void {
    const c = p.context;
    const w = mosaic.width;
    const h = mosaic.height;
    const n: u64 = @as(u64, w) * h;
    const size: Size = .{ .width = w / 2, .height = h / 2 };
    const count = size.width * size.height;
    if (made.named.len > max_named) return error.TooLarge;
    const place = kernels.develop.rawPlace(image, r.developed);
    const picture = try p.extraBuffer(work, @as(u64, count) * @sizeOf(core.Pixel));
    var masks: Masks = .{};
    defer masks.deinit(c);
    const plane_bytes = @as(u64, count) * 4;
    for (made.named) |_| {
        masks.named[masks.made] = try Buffer.init(c, plane_bytes, .{ .storage_buffer = true }, .device);
        masks.made += 1;
    }
    masks.scratch = try Buffer.init(c, plane_bytes, .{ .storage_buffer = true }, .device);
    var needs_work = false;
    for (made.named) |m| needs_work = needs_work or spatial(m.refine, place.scale);
    for (made.masked) |q| if (q.mask) |m| {
        needs_work = needs_work or spatial(m.refine, place.scale);
    };
    if (needs_work) {
        var a = try Buffer.init(c, @as(u64, count) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
        errdefer a.deinit(c);
        const t = try Buffer.init(c, @as(u64, count) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
        masks.work = .{ a, t };
    }
    for (made.named) |mk| try masks.notePaths(mk);
    for (made.masked) |q| if (q.mask) |mk| try masks.notePaths(mk);
    try masks.uploadPaths(c);
    try p.bindMasks(&masks, picture);
    const scratch = masks.scratch.?;
    const six = if (mosaic.cfa.isBayer()) null else try p.xtransKernel(gpa);
    const denoise_kernel: *Kernel = if (six) |x| &x.denoise else &p.denoise;
    if (six) |x| {
        try x.kernel.bind(c, 0, &.{ original, x.table, original, original, original, original, original, picture });
    } else try p.superpixel.bind(c, 0, &.{ original, picture });
    try p.input_color.bind(c, 0, &.{picture});
    const Planes = kernels.denoise.Planes;
    try denoise_kernel.bind(c, @backingInt(Planes.blend), &.{ target, own, scratch, scratch });

    var rec = try c.record();
    errdefer rec.deinit();
    const groups: [3]u32 = .{ kernels.groupsFor(count), 1, 1 };
    if (six) |x| {
        const push = try kernels.xtrans.Push.init(mosaic, kernels.xtrans.Push.half_pass);
        try rec.dispatch(&x.kernel, 0, std.mem.asBytes(&push), groups);
    } else {
        const push = kernels.demosaic.SuperpixelPush.init(mosaic);
        try rec.dispatch(&p.superpixel, 0, std.mem.asBytes(&push), groups);
    }
    const colour = kernels.input_color.Push.init(try kernels.develop.rawInput(gpa, image, made), count);
    try rec.dispatch(&p.input_color, 0, std.mem.asBytes(&colour), groups);
    for (made.named, 0..) |named, k| {
        try p.recordMask(&rec, &masks, masks.named[k], named, size, @intCast(k), Sets.reading, @intCast(k), 1, place);
    }
    for (made.masked, pushes) |q, push| {
        if (q.mask) |mk| {
            try p.recordMask(&rec, &masks, scratch, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, 1, place);
        } else try rec.fill(scratch, 0, plane_bytes, @bitCast(@as(f32, 1)));
        try rec.copy(original, 0, own, 0, n * 4);
        if (push) |qp| try recordDenoise(denoise_kernel, &rec, qp, depth.?);
        const blend: kernels.denoise.Push = .blending(w, h, q.opacity);
        try rec.dispatch(denoise_kernel, @backingInt(Planes.blend), std.mem.asBytes(&blend), .{ kernels.groupsFor(blend.count), 1, 1 });
    }
    try rec.submit();
    p.mark("gpu: masked denoise");
}

/// The raw samples of `image` and its levels (`params`) on the device: kept from the last
/// develop of the same image, else uploaded (and kept).
fn source(p: *Pipeline, image: raw.SensorImage, params: []const f32) Error!*const Source {
    const c = p.context;
    const id = kernels.develop.identity(image);
    if (p.kept_raw) |*s| if (s.image == id) return s;
    p.forgetSource();
    const raw_bytes = std.mem.sliceAsBytes(image.pixels);
    var samples = try Buffer.init(c, @max(std.mem.alignForward(usize, raw_bytes.len, 4), 4), .{ .storage_buffer = true }, .device);
    errdefer samples.deinit(c);
    var levels = try Buffer.init(c, @max(params.len * 4, 4), .{ .storage_buffer = true }, .device);
    errdefer levels.deinit(c);
    try c.upload(samples, 0, raw_bytes);
    try c.upload(levels, 0, std.mem.sliceAsBytes(params));
    p.mark("gpu: upload");
    p.kept_raw = .{ .image = id, .samples = samples, .params = levels };
    return &p.kept_raw.?;
}

fn forgetSource(p: *Pipeline) void {
    if (p.kept_raw) |*s| {
        s.samples.deinit(p.context);
        s.params.deinit(p.context);
    }
    p.kept_raw = null;
}

/// `kernels.highlights.survey`, kept for the next develop of the same image (it reads the whole
/// picture whatever the view).
fn survey(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, m: kernels.Multipliers, method: ?kernels.highlights.Method) Error!?kernels.highlights.Reconstruction {
    const id = kernels.develop.identity(image);
    if (p.surveyed) |v| if (v.image == id and v.method == method and std.meta.eql(v.multipliers, m)) return v.result;
    const result = try kernels.highlights.survey(gpa, p.io, image, m, method);
    p.surveyed = .{ .image = id, .method = method, .multipliers = m, .result = result };
    return result;
}

/// The noise model of `image` (`kernels.denoise.readModel`), kept for the next develop of the
/// same image.
fn noiseOf(p: *Pipeline, gpa: Allocator, image: raw.SensorImage) Error!?kernels.denoise.Model {
    const id = kernels.develop.identity(image);
    if (p.noise) |v| if (v.image == id) return v.model;
    const model = try kernels.denoise.readModel(gpa, p.io, image);
    p.noise = .{ .image = id, .model = model };
    p.mark("gpu: noise model (CPU)");
    return model;
}

/// Capture sharpening's radius read from `image` (`kernels.develop.captureRadius`), kept for
/// the next develop of the same image.
fn blurOf(p: *Pipeline, gpa: Allocator, image: raw.SensorImage) Error!?f32 {
    const id = kernels.develop.identity(image);
    if (p.blur) |v| if (v.image == id) return v.radius;
    const radius = try kernels.develop.captureRadius(gpa, p.io, image);
    p.blur = .{ .image = id, .radius = radius };
    p.mark("gpu: capture blur (CPU)");
    return radius;
}

/// The lateral chromatic aberration read from `image` (`kernels.develop.lateralCa`), kept for
/// the next develop of the same image.
fn lateralOf(p: *Pipeline, gpa: Allocator, image: raw.SensorImage) Error!?kernels.chromatic.Model {
    const id = kernels.develop.identity(image);
    if (p.lateral) |v| if (v.image == id) return v.model;
    const model = (try kernels.develop.lateralCa(gpa, p.io, image)).model;
    p.lateral = .{ .image = id, .model = model };
    p.mark("gpu: chromatic aberration (CPU)");
    return model;
}

fn extraBuffer(p: *Pipeline, work: *Work, bytes: u64) Error!Buffer {
    const b = try Buffer.init(p.context, @max(bytes, 4), .{ .storage_buffer = true }, .device);
    work.extra[work.extra_made] = b;
    work.extra_made += 1;
    return b;
}

/// The base of `view` of `image`: a kept one when it is that (now the newest), else made (and
/// kept; the oldest beyond `keep` freed).
fn base(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, view: View, made: kernels.develop.Making) Error!*const Base {
    const r = try view.resolveWith(image, made.retouch);
    const id = kernels.develop.identity(image);
    const keep = std.math.clamp(p.keep, 1, max_keep);
    const key = made.key();
    for (&p.bases, 0..) |*kept, i| if (kept.*) |b| if (b.image == id and b.view.eql(r) and b.made.eql(key)) {
        // To the front, the others moved back one.
        std.mem.copyBackwards(?Base, p.bases[1 .. i + 1], p.bases[0..i]);
        p.bases[0] = b;
        p.mark("gpu: base kept");
        return &p.bases[0].?;
    };
    // Room for the new one: the oldest beyond what is kept goes now, before more is allocated.
    for (p.bases[keep - 1 ..]) |*old| {
        if (old.*) |*b| b.buffer.deinit(p.context);
        old.* = null;
    }
    const c = p.context;
    var work: Work = undefined;
    try p.first(gpa, image, r, made, .demosaic, &work);
    // Only the demosaiced picture is read from here: the mosaic and the planes go before more
    // is made (on a High Res file they are 2.3 GB).
    var demosaiced = work.picture.?;
    work.picture = null;
    work.deinit(c);
    var demosaiced_kept = false;
    defer if (!demosaiced_kept) demosaiced.deinit(c);

    // The part asked for, at its size (the lens undone on the way); the demosaiced picture
    // itself when that is all of it.
    const area = r.developed;
    const src_width = if (r.half) area.width / 2 else area.width;
    const src_height = if (r.half) area.height / 2 else area.height;
    const push: kernels.scale.Push = .{
        .stride = src_width,
        .x = if (r.half) (r.area.x - area.x) / 2 else r.area.x - area.x,
        .y = if (r.half) (r.area.y - area.y) / 2 else r.area.y - area.y,
        .src_width = if (r.half) r.area.width / 2 else r.area.width,
        .src_height = if (r.half) r.area.height / 2 else r.area.height,
        .width = r.width,
        .height = r.height,
    };
    const optics = kernels.develop.lensModel(image, made);
    const whole = optics == null and r.frame == null and push.x == 0 and push.y == 0 and push.src_width == src_width and push.src_height == src_height and
        push.width == src_width and push.height == src_height;
    const buffer = if (whole) blk: {
        demosaiced_kept = true; // the base now
        break :blk demosaiced;
    } else blk: {
        var b = try Buffer.init(c, @as(u64, push.count()) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
        errdefer b.deinit(c);
        if (optics != null or r.frame != null) {
            const lp = kernels.develop.lensPush(optics, r, image, src_width, src_height);
            const gains = image.shading.gains[0..lp.gainCount()];
            @memcpy(p.shading_table.items(f32)[0..gains.len], gains);
            try p.lens.bind(c, 0, &.{ demosaiced, b, p.shading_table });
            try p.lens.dispatch(c, std.mem.asBytes(&lp), .{ kernels.groupsFor(lp.count()), 1, 1 });
            p.mark("gpu: lens");
        } else {
            try p.scale.bind(c, 0, &.{ demosaiced, b });
            try p.scale.dispatch(c, std.mem.asBytes(&push), .{ kernels.groupsFor(push.count()), 1, 1 });
            p.mark("gpu: scale");
        }
        break :blk b;
    };
    std.mem.copyBackwards(?Base, p.bases[1..], p.bases[0 .. max_keep - 1]);
    p.bases[0] = .{ .image = id, .view = r, .made = key, .buffer = buffer };
    return &p.bases[0].?;
}

/// The second half of the chain on a copy of `b` (it is kept as it is), as far as `last`: the
/// picture in a new device buffer the caller frees.
fn second(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, b: *const Base, options: Options, last: Stage) Error!Buffer {
    const c = p.context;
    const input = try kernels.develop.inputOf(gpa, image, options);
    const count = b.pixels();
    const bytes = @as(u64, count) * @sizeOf(core.Pixel);
    var out = try Buffer.init(c, bytes, .{ .storage_buffer = true }, .device);
    errdefer out.deinit(c);
    try p.input_color.bind(c, 0, &.{out});
    try p.agx.bind(c, 0, &.{ out, p.output_table });
    try p.cube.bind(c, 0, &.{ out, p.cube_table });
    const groups: [3]u32 = .{ kernels.groupsFor(count), 1, 1 };
    var masks: Masks = .{};
    defer masks.deinit(c);
    const place = b.view.place(image);
    const size: Size = .{ .width = b.view.width, .height = b.view.height };
    const post = reaches(last, .agx);
    const radius: ?f32 = if (reaches(last, .input_color) and options.readsBlur()) try p.blurOf(gpa, image) else null;
    if (reaches(last, .input_color)) try p.prepareStages(&masks, out, size, place.scale, options, post);
    var rec = try c.record();
    errdefer rec.deinit();
    try rec.copy(b.buffer, 0, out, 0, bytes);
    if (reaches(last, .input_color)) {
        const colour = kernels.input_color.Push.init(input.withExposure(options.inputEv(image)).kernel(), count);
        try rec.dispatch(&p.input_color, 0, std.mem.asBytes(&colour), groups);
        try p.recordStages(&rec, &masks, gpa, image, input.matrix, size, place, options, radius, post);
    }
    if (post) {
        var tone: kernels.agx.Push = .init(count, options.look);
        if (options.target) |t| {
            @memcpy(p.output_table.items(core.Pixel)[0..t.len], t);
            tone.space = 1;
        }
        try rec.dispatch(&p.agx, 0, std.mem.asBytes(&tone), groups);
        if (!options.showsPost()) {
            for (options.post, 0..) |ps, k| {
                if (ps.finish) |f| {
                    if (f.neutral()) continue;
                    const push: kernels.black_white.FinishPush = .of(f, count, size.width, place.m, place.scale, ps.opacity, ps.mask != null);
                    try rec.dispatch(&p.bw_finish, @intCast(k), std.mem.asBytes(&push), groups);
                } else if (kernels.unsharp.Push.init(ps.settings, size.width, size.height, place.scale, ps.opacity, ps.mask != null)) |push| try recordUnsharp(p, &rec, push, @intCast(k), groups);
            }
            if (options.output) |o| if (kernels.unsharp.Push.init(o, size.width, size.height, 1, 1, false)) |push| try recordUnsharp(p, &rec, push, max_post, groups);
            if (options.device) |d| {
                @memcpy(p.cube_table.items(core.Pixel)[0..d.len], d);
                const push: kernels.cube.Push = .{ .count = count };
                try rec.dispatch(&p.cube, 0, std.mem.asBytes(&push), groups);
            }
        }
    }
    try rec.submit();
    return out;
}

/// The passes of one sharpening on the formed picture, with descriptor set `set`.
fn recordUnsharp(p: *Pipeline, rec: *Recording, push: kernels.unsharp.Push, set: u32, groups: [3]u32) Error!void {
    const passes = push.passes();
    for (passes.slice()) |step| {
        const q = push.with(step.mode, step.scale);
        try rec.dispatch(&p.unsharp, set, std.mem.asBytes(&q), groups);
    }
}

/// The device memory of a develop's masks.
const Masks = struct {
    named: [max_named]Buffer = undefined,
    made: usize = 0,
    scratch: ?Buffer = null,
    /// Two planes of four floats for the guided filter and the blur.
    work: ?[2]Buffer = null,
    /// Capture sharpening's luma, estimate, temp and ratio planes.
    sharpen: ?[4]Buffer = null,
    /// Sharpening's luma, temp and three blur planes.
    unsharp: ?[5]Buffer = null,
    /// Local contrast's pyramids: the brightness, the remapped detail, the sum.
    pyramids: ?[3]Buffer = null,
    /// The masks of the post stages, kept for after AgX (`post_made` made; a post stage without
    /// a mask has none, and its set reads the picture in its place).
    post: [max_post]?Buffer = @splat(null),
    /// The colour equalizers' tables, one after another in stage order (host memory: written
    /// once, read by every pixel).
    tables: ?Buffer = null,
    /// Every path's segments, one after another (host memory), and where each path's begin.
    paths: ?Buffer = null,
    path_segments: [max_paths][]const core.Pixel = undefined,
    path_first: [max_paths]u32 = undefined,
    path_len: usize = 0,

    const max_paths = 64;

    /// The paths of `mk` noted for `uploadPaths` (each once).
    fn notePaths(m: *Masks, mk: kmask.Mask) Error!void {
        for (mk.parts) |part| if (part.source == .shape and part.source.shape == .path) {
            const segs = part.source.shape.path.segments;
            if (m.pathFirst(segs) != null) continue;
            if (m.path_len == max_paths) return error.TooLarge;
            const end = if (m.path_len == 0) 0 else m.path_first[m.path_len - 1] + @as(u32, @intCast(m.path_segments[m.path_len - 1].len));
            m.path_segments[m.path_len] = segs;
            m.path_first[m.path_len] = end;
            m.path_len += 1;
        };
    }

    /// Where `segs` begin in the paths' buffer.
    fn pathFirst(m: *const Masks, segs: []const core.Pixel) ?u32 {
        for (m.path_segments[0..m.path_len], m.path_first[0..m.path_len]) |have, at| {
            if (have.ptr == segs.ptr and have.len == segs.len) return at;
        }
        return null;
    }

    /// The noted paths into one buffer (none: no buffer).
    fn uploadPaths(m: *Masks, c: *Context) Error!void {
        if (m.path_len == 0) return;
        const total = m.path_first[m.path_len - 1] + m.path_segments[m.path_len - 1].len;
        m.paths = try Buffer.init(c, @max(total, 1) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .host);
        const out = m.paths.?.items(core.Pixel);
        for (m.path_segments[0..m.path_len], m.path_first[0..m.path_len]) |segs, at| @memcpy(out[at..][0..segs.len], segs);
    }

    fn deinit(m: *Masks, c: *Context) void {
        if (m.paths) |*b| b.deinit(c);
        if (m.tables) |*b| b.deinit(c);
        for (&m.post) |*b| if (b.*) |*x| x.deinit(c);
        if (m.unsharp) |*s| for (s) |*b| b.deinit(c);
        if (m.pyramids) |*s| for (s) |*b| b.deinit(c);
        if (m.sharpen) |*s| for (s) |*b| b.deinit(c);
        if (m.work) |*w| for (w) |*b| b.deinit(c);
        if (m.scratch) |*b| b.deinit(c);
        for (m.named[0..m.made]) |*b| b.deinit(c);
    }
};

const Size = struct { width: u32, height: u32 };

fn spatial(r: kmask.Refine, scale: f32) bool {
    return kmask.scaledRadius(r.feather, scale) != 0 or kmask.blurRadius(r.blur, scale) != 0;
}

/// Makes the buffers the stages of `options` need (with `post`, those after AgX too) and binds
/// the mask kernels to them.
fn prepareStages(p: *Pipeline, m: *Masks, picture: Buffer, size: Size, scale: f32, options: Options, post: bool) Error!void {
    const c = p.context;
    const count = size.width * size.height;
    const posts = post and (options.post.len != 0 or options.output != null);
    if (options.stages.len == 0 and !posts) return;
    if (options.named.len > max_named) return error.TooLarge;
    if (options.post.len > max_post) return error.TooLarge;
    const plane_bytes = @as(u64, count) * 4;
    var needs_work = false;
    var needs_scratch = false;
    var needs_sharpen = false;
    for (options.named) |n| needs_work = needs_work or spatial(n.refine, scale);
    var equalizers: usize = 0;
    var pyramid: u32 = 0;
    for (options.stages) |s| switch (s) {
        .sharpen => needs_sharpen = true,
        .colour_equalizer => equalizers += 1,
        .local_contrast => |q| if (kernels.local_contrast.Layout.of(q.settings, size.width, size.height, scale)) |l| {
            pyramid = @max(pyramid, l.total);
        },
        else => {},
    };
    for (options.stages) |s| switch (s) {
        inline else => |e| if (e.mask) |mk| {
            needs_scratch = true;
            needs_work = needs_work or spatial(mk.refine, scale);
        },
    };
    if (post) for (options.post) |ps| if (ps.mask) |mk| {
        needs_scratch = true;
        needs_work = needs_work or spatial(mk.refine, scale);
    };
    for (options.named) |_| {
        m.named[m.made] = try Buffer.init(c, plane_bytes, .{ .storage_buffer = true }, .device);
        m.made += 1;
    }
    if (needs_scratch) m.scratch = try Buffer.init(c, plane_bytes, .{ .storage_buffer = true }, .device);
    if (needs_work) {
        var a = try Buffer.init(c, @as(u64, count) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
        errdefer a.deinit(c);
        const t = try Buffer.init(c, @as(u64, count) * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .device);
        m.work = .{ a, t };
    }
    if (needs_sharpen) {
        var planes: [4]Buffer = undefined;
        var made: usize = 0;
        errdefer for (planes[0..made]) |*b| b.deinit(c);
        for (&planes) |*b| {
            b.* = try Buffer.init(c, plane_bytes, .{ .storage_buffer = true }, .device);
            made += 1;
        }
        m.sharpen = planes;
    }
    if (posts and !options.showsPost()) {
        for (options.post, 0..) |ps, k| if (ps.mask != null) {
            m.post[k] = try Buffer.init(c, plane_bytes, .{ .storage_buffer = true }, .device);
        };
        var sharpens = options.output != null;
        for (options.post) |ps| sharpens = sharpens or ps.finish == null;
        if (sharpens) {
            var planes: [5]Buffer = undefined;
            var made: usize = 0;
            errdefer for (planes[0..made]) |*b| b.deinit(c);
            for (&planes) |*b| {
                b.* = try Buffer.init(c, plane_bytes, .{ .storage_buffer = true }, .device);
                made += 1;
            }
            m.unsharp = planes;
            const u = m.unsharp.?;
            for (0..max_post + 1) |k| {
                const mask_plane = if (k < max_post) m.post[k] orelse picture else picture;
                try p.unsharp.bind(c, @intCast(k), &.{ picture, u[0], u[1], u[2], u[3], u[4], mask_plane });
            }
        }
        for (options.post, 0..) |ps, k| if (ps.finish != null) {
            try p.bw_finish.bind(c, @intCast(k), &.{ picture, m.post[k] orelse picture });
        };
    }
    for (options.named) |mk| try m.notePaths(mk);
    for (options.stages) |st| switch (st) {
        inline else => |e| if (e.mask) |mk| try m.notePaths(mk),
    };
    for (options.post) |ps| if (ps.mask) |mk| try m.notePaths(mk);
    try m.uploadPaths(c);
    try p.bindMasks(m, picture);
    if (m.scratch) |s| try p.exposure_mask.bind(c, 0, &.{ picture, s });
    try p.exposure.bind(c, 0, &.{picture});
    // Without a mask the picture stands in for it (not read).
    try p.matrix_mask.bind(c, 0, &.{ picture, m.scratch orelse picture });
    try p.colour_grading.bind(c, 0, &.{ picture, m.scratch orelse picture });
    try p.bw_mix.bind(c, 0, &.{ picture, m.scratch orelse picture });
    try p.graduated.bind(c, 0, &.{ picture, m.scratch orelse picture });
    try p.vignette.bind(c, 0, &.{ picture, m.scratch orelse picture });
    if (pyramid != 0) {
        var planes: [3]Buffer = undefined;
        var made: usize = 0;
        errdefer for (planes[0..made]) |*b| b.deinit(c);
        for (&planes) |*b| {
            b.* = try Buffer.init(c, @as(u64, pyramid) * 4, .{ .storage_buffer = true }, .device);
            made += 1;
        }
        m.pyramids = planes;
        try p.local_contrast.bind(c, 0, &.{ picture, planes[0], planes[1], planes[2], m.scratch orelse picture });
    }
    if (m.sharpen) |sp| try p.sharpen.bind(c, 0, &.{ picture, sp[0], sp[1], sp[2], sp[3], m.scratch orelse picture });
    if (equalizers != 0) {
        const eq = kernels.colour_equalizer;
        m.tables = try Buffer.init(c, equalizers * eq.table_size * @sizeOf(core.Pixel), .{ .storage_buffer = true }, .host);
        const out = m.tables.?.items(core.Pixel);
        var k: usize = 0;
        for (options.stages) |s| switch (s) {
            .colour_equalizer => |q| {
                out[k * eq.table_size ..][0..eq.table_size].* = eq.table(q.settings);
                k += 1;
            },
            else => {},
        };
        try p.colour_equalizer.bind(c, 0, &.{ picture, m.scratch orelse picture, m.tables.? });
    }
}

/// Binds the mask kernels to `picture` and the planes of `m`.
fn bindMasks(p: *Pipeline, m: *const Masks, picture: Buffer) Error!void {
    const c = p.context;
    // A binding a pass does not read still needs a buffer: the picture stands in.
    const work = if (m.work) |w| w[0] else picture;
    const paths = m.paths orelse picture;
    for (m.named[0..m.made], 0..) |named, n| {
        try p.mask_part.bind(c, @intCast(n), &.{ picture, named, named, paths });
        try p.mask_refine.bind(c, @intCast(n), &.{ picture, named, work });
        if (m.scratch) |s| try p.mask_part.bind(c, @intCast(Sets.reading + n), &.{ picture, s, named, paths });
    }
    if (m.scratch) |s| {
        try p.mask_part.bind(c, Sets.scratch, &.{ picture, s, s, paths });
        try p.mask_refine.bind(c, Sets.refine_scratch, &.{ picture, s, work });
    }
    if (m.work) |w| {
        try p.box.bind(c, 0, &.{ w[0], w[1] });
        try p.box.bind(c, 1, &.{ w[1], w[0] });
    }
}

/// Records the named masks, then each stage, on the picture (after input colour); with `post`,
/// then the masks of the post stages, each into its own plane (or the one shown). `radius`:
/// capture sharpening's, read from the photo.
fn recordStages(p: *Pipeline, rec: *Recording, m: *const Masks, gpa: Allocator, image: raw.SensorImage, primary: core.Mat3, size: Size, place: kmask.Place, options: Options, radius: ?f32, post: bool) Error!void {
    if (options.stages.len == 0 and !(post and options.post.len != 0)) return;
    const count = size.width * size.height;
    const prescale = options.prescale(image);
    for (options.named, 0..) |named, n| {
        try p.recordMask(rec, m, m.named[n], named, size, @intCast(n), Sets.reading, @intCast(n), prescale, place);
    }
    const groups: [3]u32 = .{ kernels.groupsFor(count), 1, 1 };
    var equalized: usize = 0;
    const keeps = post and !options.showsPost();
    for (options.stages, 0..) |s, at| switch (s) {
        .sharpen => |sh| {
            // The mask is made even when the sharpening vanishes at this scale: the mask view reads it.
            if (sh.mask) |mk| try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, prescale, place);
            var settings = sh.settings;
            if (sh.auto) if (radius) |r| {
                settings.radius = r;
            };
            const push = kernels.sharpen.Push.init(settings, size.width, size.height, place.scale, prescale, sh.opacity, sh.mask != null) orelse continue;
            for (kernels.sharpen.passes(push).slice()) |mode| {
                const q = push.with(mode);
                try rec.dispatch(&p.sharpen, 0, std.mem.asBytes(&q), groups);
            }
        },
        .exposure => |e| {
            const factor = kernels.exposure.gain(e.ev);
            if (e.mask) |mk| {
                try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, 1, place);
                const push: kmask.ExposurePush = .{ .count = count, .factor = factor, .opacity = e.opacity };
                try rec.dispatch(&p.exposure_mask, 0, std.mem.asBytes(&push), groups);
            } else {
                const push: kernels.exposure.Push = .{ .factor = @mulAdd(f32, factor - 1, e.opacity, 1), .count = count };
                try rec.dispatch(&p.exposure, 0, std.mem.asBytes(&push), groups);
            }
        },
        .colour_equalizer => |q| {
            if (q.mask) |mk| try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, 1, place);
            const table_at: u32 = @intCast(equalized * kernels.colour_equalizer.table_size);
            equalized += 1;
            if (q.settings.neutral()) continue;
            const push: kernels.colour_equalizer.Push = .{ .count = count, .base = table_at, .opacity = q.opacity, .masked = @intFromBool(q.mask != null) };
            try rec.dispatch(&p.colour_equalizer, 0, std.mem.asBytes(&push), groups);
        },
        .local_contrast => |q| {
            if (q.mask) |mk| try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, 1, place);
            if (!(q.opacity > 0)) continue;
            const layout = kernels.local_contrast.Layout.of(q.settings, size.width, size.height, place.scale) orelse continue;
            try p.recordContrast(rec, m.pyramids.?, layout, .init(q.settings, q.opacity, q.mask != null));
        },
        .graduated => |q| {
            if (q.mask) |mk| try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, 1, place);
            if (q.settings.neutral()) continue;
            const push: kernels.graduated.Push = .of(q.settings, count, size.width, place, q.opacity, q.mask != null);
            try rec.dispatch(&p.graduated, 0, std.mem.asBytes(&push), groups);
        },
        .vignette => |q| {
            if (q.mask) |mk| try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, 1, place);
            if (q.settings.neutral()) continue;
            const push: kernels.vignette.Push = .of(q.settings, count, size.width, options.crop.framedPlace(place), q.opacity, q.mask != null);
            try rec.dispatch(&p.vignette, 0, std.mem.asBytes(&push), groups);
        },
        .colour_grading => |q| {
            if (q.mask) |mk| try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, 1, place);
            if (q.settings.neutral()) continue;
            const push: kernels.colour_grading.Push = .of(q.settings, count, q.opacity, q.mask != null);
            try rec.dispatch(&p.colour_grading, 0, std.mem.asBytes(&push), groups);
        },
        .black_white => |q| {
            if (q.mask) |mk| {
                try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, 1, place);
                // The finish that goes with it keeps the same mask.
                if (keeps) for (options.post, 0..) |ps, k| if (ps.stage == at and ps.mask != null) {
                    try rec.copy(m.scratch.?, 0, m.post[k].?, 0, @as(u64, count) * 4);
                };
            }
            const push: kernels.black_white.MixPush = .of(q.mix, count, q.opacity, q.mask != null);
            try rec.dispatch(&p.bw_mix, 0, std.mem.asBytes(&push), groups);
        },
        .white_balance => |w| {
            const matrix = try kernels.develop.rebalance(gpa, image, primary, w.white, w.adaptation);
            if (w.mask) |mk| try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, prescale, place);
            const push: kmask.MatrixPush = .init(matrix.kernel(), @splat(0), count, w.opacity, w.mask != null);
            try rec.dispatch(&p.matrix_mask, 0, std.mem.asBytes(&push), groups);
        },
        .raw => |w| if (w.mask) |mk| try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, prescale, place),
    };
    if (post and options.showsPost()) {
        // The last post stage's mask, read like an exposure's.
        const last = options.post[options.post.len - 1];
        if (last.mask) |mk| try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, 1, place);
        try recordOverlay(p, rec, count, last.mask != null);
        return;
    }
    if (post) for (options.post, 0..) |ps, k| if (ps.mask) |mk| if (ps.stage == null) {
        try p.recordMask(rec, m, m.scratch.?, mk, size, Sets.scratch, Sets.reading, Sets.refine_scratch, 1, place);
        try rec.copy(m.scratch.?, 0, m.post[k].?, 0, @as(u64, count) * 4);
    };
    if (options.show_mask and options.post.len == 0) {
        const shown = switch (options.stages[options.stages.len - 1]) {
            inline else => |e| e.mask != null,
        };
        try recordOverlay(p, rec, count, shown);
    }
}

/// The passes of one local contrast, every round of γ (the device does not read the picture's
/// range first; a round no pixel is near adds nothing).
fn recordContrast(p: *Pipeline, rec: *Recording, pyramids: [3]Buffer, layout: kernels.local_contrast.Layout, push: kernels.local_contrast.Push) Error!void {
    const lc = kernels.local_contrast;
    try rec.fill(pyramids[2], 0, @as(u64, layout.total) * 4, 0);
    const Ctx = struct {
        p: *Pipeline,
        rec: *Recording,
        layout: *const lc.Layout,
        base: lc.Push,

        fn f(c: *const @This(), step: lc.Step) Error!void {
            const q = lc.pushOf(c.base, c.layout, step);
            if (q.count == 0) return;
            try c.rec.dispatch(&c.p.local_contrast, 0, std.mem.asBytes(&q), .{ kernels.groupsFor(q.count), 1, 1 });
        }
    };
    const ctx: Ctx = .{ .p = p, .rec = rec, .layout = &layout, .base = push };
    try lc.passes(&layout, 0, lc.samples(push.edge) - 1, &ctx, Ctx.f);
}

/// The picture a dim grey, the scratch mask (`shown`; else everywhere) yellow over it.
fn recordOverlay(p: *Pipeline, rec: *Recording, count: u32, shown: bool) Error!void {
    const groups: [3]u32 = .{ kernels.groupsFor(count), 1, 1 };
    const grey: kmask.MatrixPush = .init(kmask.overlay.grey, @splat(0), count, 1, false);
    try rec.dispatch(&p.matrix_mask, 0, std.mem.asBytes(&grey), groups);
    const yellow: kmask.MatrixPush = .init(.{ .cols = @splat(@splat(0)) }, kmask.overlay.yellow, count, kmask.overlay.strength, shown);
    try rec.dispatch(&p.matrix_mask, 0, std.mem.asBytes(&yellow), groups);
}

/// Records mask `mk` into `target`: its parts with set `own` (ranges) or `reading + n` (named mask
/// `n`), then its refinement with set `refine_set`.
fn recordMask(p: *Pipeline, rec: *Recording, m: *const Masks, target: Buffer, mk: kmask.Mask, size: Size, own: u32, reading: u32, refine_set: u32, prescale: f32, place: kmask.Place) Error!void {
    const scale = place.scale;
    const count = size.width * size.height;
    const groups: [3]u32 = .{ kernels.groupsFor(count), 1, 1 };
    if (mk.parts.len == 0) try rec.fill(target, 0, @as(u64, count) * 4, @bitCast(@as(f32, 1)));
    for (mk.parts, 0..) |part, n| {
        var push: kmask.PartPush = .{ .count = count, .width = size.width, .op = @backingInt(part.op), .source = @backingInt(kmask.PartPush.Source.range), .channel = 0, .invert = 0, .first = @intFromBool(n == 0), .p0 = 0, .p1 = 0, .p2 = 0, .p3 = 0, .prescale = prescale };
        var set = own;
        switch (part.source) {
            .range => |r| {
                push.channel = @backingInt(r.channel);
                push.invert = @intFromBool(r.invert);
                push.p0 = r.points[0];
                push.p1 = r.points[1];
                push.p2 = r.points[2];
                push.p3 = r.points[3];
            },
            .shape => |shape| {
                const d = kmask.drawn(shape, place);
                push.source = @backingInt(switch (d.kind) {
                    .gradient => kmask.PartPush.Source.gradient,
                    .ellipse => kmask.PartPush.Source.ellipse,
                    .path => kmask.PartPush.Source.path,
                });
                if (d.kind == .path) {
                    push.seg_first = m.pathFirst(d.segments) orelse return error.TooLarge;
                    push.seg_count = @intCast(d.segments.len);
                    push.sx = d.scale[0];
                    push.sy = d.scale[1];
                    push.bx0 = d.box[0];
                    push.by0 = d.box[1];
                    push.bx1 = d.box[2];
                    push.by1 = d.box[3];
                }
                push.a0 = d.a[0];
                push.a1 = d.a[1];
                push.a2 = d.a[2];
                push.a3 = d.a[3];
                push.a4 = d.a[4];
                push.a5 = d.a[5];
                push.feather = d.feather;
            },
            .plane => |k| {
                push.source = @backingInt(kmask.PartPush.Source.plane);
                set = reading + k;
            },
        }
        try rec.dispatch(&p.mask_part, set, std.mem.asBytes(&push), groups);
    }
    const r = mk.refine;
    const refine = struct {
        fn pass(pl: *Pipeline, rc: *Recording, s: u32, mode: kmask.Mode, push: kmask.RefinePush, g: [3]u32) Error!void {
            var q = push;
            q.mode = @backingInt(mode);
            try rc.dispatch(&pl.mask_refine, s, std.mem.asBytes(&q), g);
        }
    };
    const plain: kmask.RefinePush = .{ .count = count, .mode = 0, .prescale = prescale, .gamma = 1 };
    const feather = kmask.scaledRadius(r.feather, scale);
    if (feather != 0) {
        try refine.pass(p, rec, refine_set, .guide_inputs, plain, groups);
        try p.recordBox(rec, size, feather);
        try refine.pass(p, rec, refine_set, .guide_coefficients, plain, groups);
        try p.recordBox(rec, size, feather);
        try refine.pass(p, rec, refine_set, .guide_apply, plain, groups);
    }
    const blur = kmask.blurRadius(r.blur, scale);
    if (blur != 0) {
        try refine.pass(p, rec, refine_set, .spread, plain, groups);
        for (0..3) |_| try p.recordBox(rec, size, blur);
        try refine.pass(p, rec, refine_set, .gather, plain, groups);
    }
    if (r.contrast != 0) {
        var q = plain;
        q.gamma = kmask.contrastGamma(r.contrast);
        try refine.pass(p, rec, refine_set, .curve, q, groups);
    }
}

/// A box of `radius` over the first work plane, in place: along rows into the second, then
/// along columns back. One invocation per line: splitting lines into blocks, or turning the
/// plane to walk rows as columns, measured slower on the RX 6650 XT.
fn recordBox(p: *Pipeline, rec: *Recording, size: Size, radius: u32) Error!void {
    for ([_]u32{ 0, 1 }) |columns| {
        const push: kmask.BoxPush = .{ .width = size.width, .height = size.height, .radius = radius, .columns = columns };
        try rec.dispatch(&p.box, columns, std.mem.asBytes(&push), .{ kernels.groupsFor(push.lines()), 1, 1 });
    }
}

/// The picture developed to sRGB-encoded values in [0, 1], in a new image the caller frees.
pub fn develop(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, options: Options) Error!core.Image {
    return p.developView(gpa, image, try kernels.develop.wholeView(image, options.crop), options);
}

/// `develop` of a view: a part of the picture, at a size.
pub fn developView(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, view: View, options: Options) Error!core.Image {
    const b = try p.base(gpa, image, view, options.making());
    var out = try p.second(gpa, image, b, options, .agx);
    defer out.deinit(p.context);
    p.mark("gpu: input colour to AgX");
    var picture = try core.Image.init(gpa, b.view.width, b.view.height);
    errdefer picture.deinit(gpa);
    try p.context.download(out, 0, std.mem.sliceAsBytes(picture.pixels));
    p.mark("gpu: download");
    return picture;
}

/// `view` of the scene: linear Rec.2020 with the exposure and the stages, before AgX (what
/// `kernels.agx.autoRange` reads), in a new image the caller frees.
pub fn scene(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, view: View, options: Options) Error!core.Image {
    const b = try p.base(gpa, image, view, options.making());
    var out = try p.second(gpa, image, b, options, .input_color);
    defer out.deinit(p.context);
    p.mark("gpu: input colour and stages");
    var picture = try core.Image.init(gpa, b.view.width, b.view.height);
    errdefer picture.deinit(gpa);
    try p.context.download(out, 0, std.mem.sliceAsBytes(picture.pixels));
    p.mark("gpu: download");
    return picture;
}

/// The size of a `display`ed picture: upright.
pub const Shown = struct { width: u32, height: u32 };

/// `view` of `image` developed and made ready for the screen (`kernels.display`: upright words
/// with clipping marks) into `out` (a device buffer) from word `offset`, which must leave room
/// for it. Nothing comes back to the host.
pub fn display(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, view: View, options: Options, out: Buffer, offset: u32) Error!Shown {
    const c = p.context;
    const b = try p.base(gpa, image, view, options.making());
    const push = kernels.display.Push.init(b.view.width, b.view.height, image.orientation, offset);
    if ((@as(u64, offset) + push.count()) * 4 > out.size) return error.TooLarge;
    var picture = try p.second(gpa, image, b, options, .agx);
    defer picture.deinit(c);
    p.mark("gpu: input colour to AgX");
    try p.screen.bind(c, 0, &.{ picture, out });
    try p.screen.dispatch(c, std.mem.asBytes(&push), .{ kernels.groupsFor(push.count()), 1, 1 });
    p.mark("gpu: display");
    const size = image.orientation.size(b.view.width, b.view.height);
    return .{ .width = size[0], .height = size[1] };
}

/// The chain run as far as `last`, and what that stage left (for finding which stage two
/// backends part ways at). Free with `Output.deinit`.
pub fn developUpTo(p: *Pipeline, gpa: Allocator, image: raw.SensorImage, options: Options, last: Stage) Error!Output {
    const c = p.context;
    if (!reaches(last, .demosaic)) {
        const r = try (View{}).resolve(image);
        var work: Work = undefined;
        try p.first(gpa, image, r, options.making(), last, &work);
        defer work.deinit(c);
        const mosaic = try gpa.alloc(f32, @intCast(r.developed.area()));
        errdefer gpa.free(mosaic);
        try c.download(work.mosaic, 0, std.mem.sliceAsBytes(mosaic));
        return .{ .mosaic = mosaic };
    }
    const b = try p.base(gpa, image, .{}, options.making());
    var out = try p.second(gpa, image, b, options, last);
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
    const b = try p.base(gpa, image, view, options.making());
    const width = b.view.width;
    const height = b.view.height;
    var picture = try p.second(gpa, image, b, options, .agx);
    defer picture.deinit(c);
    p.mark("gpu: input colour to AgX");
    const bits: u32 = if (depth == .@"8") 8 else 16;
    const push = kernels.quantize.Push.init(width, height, image.orientation, bits, @intCast(channels.count()));
    var words = try Buffer.init(c, @as(u64, push.words()) * 4, .{ .storage_buffer = true }, .device);
    defer words.deinit(c);
    try p.quantize.bind(c, 0, &.{ picture, words });
    try p.quantize.dispatch(c, std.mem.asBytes(&push), .{ kernels.groupsFor(push.words()), 1, 1 });
    p.mark("gpu: quantize");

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
    p.mark("gpu: download");
    return owned;
}
