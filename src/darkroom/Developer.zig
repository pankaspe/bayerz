//! Develops what the canvas asks for into the photos the renderer draws, without bringing the
//! picture back to the host: on the GPU, the chain's last kernel writes the screen's words
//! straight into a device buffer the renderer reads (`bz_render.Renderer.Photos`). On the CPU
//! the same words land in memory. The photos are `slots` of the viewport's size: four shown (the
//! edit's preview and sharp view, the same two of the picture before the edit) and one more,
//! so a develop on another thread writes into a slot nothing on screen reads.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const raw = @import("bz_raw");
const kernels = @import("bz_kernels");
const gpu = @import("bz_gpu");
const render = @import("bz_render");
const canvas = @import("bz_ui").canvas;

const Developer = @This();

/// A slot's number, below `slots`.
pub const Slot = u8;
pub const slots = 5;

pub const Error = gpu.Pipeline.Error || error{ OutOfMemory, OutOfBounds, Canceled };

const Device = struct {
    context: *gpu.Context,
    pipeline: gpu.Pipeline,
    store: ?gpu.Buffer = null,
};

gpa: Allocator,
io: std.Io,
device: ?Device,
/// The CPU's photos.
host: []u32 = &.{},
/// Words of one slot.
slot_words: u32 = 0,
/// Gives each develop a stamp of its own.
next_stamp: u64 = 1,
/// When set, each phase of a develop is marked in it.
phases: ?*core.Phases = null,

/// A developer on `context`'s device (which must outlive it), or on the CPU when null.
pub fn init(gpa: Allocator, io: std.Io, context: ?*gpu.Context) gpu.Context.Error!Developer {
    var d: Developer = .{ .gpa = gpa, .io = io, .device = null };
    if (context) |c| {
        var pipeline = try gpu.Pipeline.init(c, io);
        // The preview and the sharp view stay ready for the next change of the edit.
        pipeline.keep = 2;
        d.device = .{ .context = c, .pipeline = pipeline };
    }
    return d;
}

pub fn deinit(d: *Developer) void {
    if (d.device) |*v| {
        if (v.store) |*b| b.deinit(v.context);
        v.pipeline.deinit();
    }
    d.gpa.free(d.host);
    d.* = undefined;
}

/// Makes room for photos of up to `width` × `height` (a viewport, with a pixel to spare each
/// way); true when the photos were made again (every layer is then gone).
pub fn reserve(d: *Developer, width: u32, height: u32) Error!bool {
    const need = std.math.cast(u32, @as(u64, width + 2) * (height + 2)) orelse return error.OutOfBounds;
    if (need <= d.slot_words) return false;
    // Some room to grow, so a window widened by hand does not start again at each step.
    const words = std.math.cast(u32, @as(u64, need) * 5 / 4) orelse need;
    const total = @as(u64, words) * slots;
    if (total > kernels.gpu_max_pixels) return error.OutOfBounds;
    if (d.device) |*v| {
        const fresh = try gpu.Buffer.init(v.context, total * 4, .{ .storage_buffer = true }, .device);
        if (v.store) |*b| b.deinit(v.context);
        v.store = fresh;
    } else {
        const fresh = try d.gpa.alloc(u32, @intCast(total));
        d.gpa.free(d.host);
        d.host = fresh;
    }
    d.slot_words = words;
    return true;
}

/// The first slot none of `shown` lies in.
pub fn spare(d: *const Developer, shown: []const ?canvas.Layer) Slot {
    std.debug.assert(shown.len < slots);
    var used: [slots]bool = @splat(false);
    for (shown) |l| if (l) |layer| if (d.slot_words > 0) {
        const i = layer.offset / d.slot_words;
        if (i < slots) used[i] = true;
    };
    for (used, 0..) |u, i| if (!u) return @intCast(i);
    unreachable;
}

/// The photos for the renderer.
pub fn photos(d: *const Developer) ?render.Renderer.Photos {
    if (d.slot_words == 0) return null;
    if (d.device) |v| return .{ .gpu = v.store.? };
    return .{ .cpu = d.host };
}

/// Forgets what was kept of the last pictures (a new photo).
pub fn forget(d: *Developer) void {
    if (d.device) |*v| v.pipeline.forget();
}

/// Develops `want` of `image` with `options` into `slot`.
pub fn develop(d: *Developer, slot: Slot, image: raw.SensorImage, want: canvas.Want, options: kernels.develop.Options) Error!canvas.Layer {
    std.debug.assert(slot < slots);
    if (@as(u64, want.width) * want.height > d.slot_words) return error.OutOfBounds;
    const r = want.region;
    const view = try kernels.develop.uprightView(image, .{ .x = r.x, .y = r.y, .width = r.width, .height = r.height }, want.width, want.height);
    const offset = @as(u32, slot) * d.slot_words;
    if (d.device) |*v| {
        v.pipeline.phases = d.phases;
        const shown = try v.pipeline.display(d.gpa, image, view, options, v.store.?, offset);
        std.debug.assert(shown.width == want.width and shown.height == want.height);
    } else {
        var picture = try kernels.develop.developView(d.gpa, d.io, image, view, options);
        defer picture.deinit(d.gpa);
        if (d.phases) |p| p.mark("cpu: develop");
        try kernels.display.into(d.io, picture, .init(picture.width, picture.height, image.orientation, offset), d.host);
        if (d.phases) |p| p.mark("cpu: display");
    }
    defer d.next_stamp += 1;
    return .{ .offset = offset, .want = want, .stamp = d.next_stamp };
}

/// What a preview tells about the picture: its clipped shares and the histogram of what the
/// screen shows, 256 levels of red, green and blue.
pub const Reading = struct {
    shares: canvas.Shares,
    histogram: [3][256]u32,
};

/// Reads `layer`'s pixels: the share marked near white and near black, and the histogram. On
/// the GPU its words are read back (a preview: a few MB).
pub fn read(d: *Developer, layer: canvas.Layer) Error!Reading {
    var out: Reading = .{ .shares = .{ .highlights = 0, .shadows = 0 }, .histogram = @splat(@splat(0)) };
    const n = @as(usize, layer.want.width) * layer.want.height;
    if (n == 0) return out;
    const words: []const u32 = if (d.device) |*v| blk: {
        const copy = try d.gpa.alloc(u32, n);
        errdefer d.gpa.free(copy);
        try v.context.download(v.store.?, @as(u64, layer.offset) * 4, std.mem.sliceAsBytes(copy));
        break :blk copy;
    } else d.host[layer.offset..][0..n];
    defer if (d.device != null) d.gpa.free(words);
    var high: u64 = 0;
    var low: u64 = 0;
    for (words) |w| {
        high += @intFromBool(w & kernels.display.mark_highlight != 0);
        low += @intFromBool(w & kernels.display.mark_shadow != 0);
        out.histogram[0][@as(u8, @truncate(w >> 16))] += 1;
        out.histogram[1][@as(u8, @truncate(w >> 8))] += 1;
        out.histogram[2][@as(u8, @truncate(w))] += 1;
    }
    const total: f64 = @floatFromInt(n);
    out.shares = .{ .highlights = @as(f64, @floatFromInt(high)) / total, .shadows = @as(f64, @floatFromInt(low)) / total };
    return out;
}
