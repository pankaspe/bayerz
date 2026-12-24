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
const codec = @import("bz_codec");
const canvas = @import("bz_ui").canvas;
const scopes = @import("bz_ui").scopes;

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
/// Gives each develop a stamp of its own (on the developing thread).
next_stamp: u64 = 1,
/// Gives each thumbnail shown a stamp of its own (on the interface's thread).
next_thumb_stamp: u64 = 1 << 63,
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
    // A screen larger than the device's buffer can hold is developed smaller (`max_slot_words`).
    const need: u32 = @intCast(@min(@as(u64, width + 2) * (height + 2), max_slot_words));
    if (need <= d.slot_words) return false;
    // Some room to grow, so a window widened by hand does not start again at each step.
    const words: u32 = @intCast(@min(@as(u64, need) * 5 / 4, max_slot_words));
    const total = @as(u64, words) * slots;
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

/// The most words a slot holds: all slots within one buffer the kernels can address.
pub const max_slot_words: u32 = kernels.gpu_max_pixels / slots;

/// The first slot none of `shown` lies in, nor `busy` (a develop writing it).
pub fn spare(d: *const Developer, shown: []const ?canvas.Layer, busy: ?Slot) Slot {
    std.debug.assert(shown.len + @intFromBool(busy != null) < slots);
    var used: [slots]bool = @splat(false);
    if (busy) |b| used[b] = true;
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

/// Develops `want` of the picture `options.crop` keeps of `image` with `options` into `slot`.
pub fn develop(d: *Developer, slot: Slot, image: raw.SensorImage, want: canvas.Want, options: kernels.develop.Options) Error!canvas.Layer {
    std.debug.assert(slot < slots);
    if (@as(u64, want.width) * want.height > d.slot_words) return error.OutOfBounds;
    const r = want.region;
    const view = try kernels.develop.framedView(image, options.crop, .{ .x = r.x, .y = r.y, .width = r.width, .height = r.height }, want.width, want.height);
    const offset = @as(u32, slot) * d.slot_words;
    var cpu = d.device == null;
    if (d.device) |*v| {
        v.pipeline.phases = d.phases;
        if (v.pipeline.display(d.gpa, image, view, options, v.store.?, offset)) |shown| {
            std.debug.assert(shown.width == want.width and shown.height == want.height);
        } else |err| switch (err) {
            // More than the device holds at once: this photo is developed on the CPU, its
            // words copied into the device's slot.
            error.TooLarge, error.OutOfDeviceMemory => {
                const words = try d.gpa.alloc(u32, @as(usize, want.width) * want.height);
                defer d.gpa.free(words);
                cpu = true;
                try d.onCpu(image, view, options, 0, words);
                try v.context.upload(v.store.?, @as(u64, offset) * 4, std.mem.sliceAsBytes(words));
            },
            else => |e| return e,
        }
    } else try d.onCpu(image, view, options, offset, d.host);
    defer d.next_stamp += 1;
    return .{ .offset = offset, .want = want, .stamp = d.next_stamp, .cpu = cpu };
}

/// `view` of `image` developed with `options` on the CPU, its screen words into `out` at
/// `offset`.
fn onCpu(d: *Developer, image: raw.SensorImage, view: kernels.develop.View, options: kernels.develop.Options, offset: u32, out: []u32) Error!void {
    var picture = try kernels.develop.developView(d.gpa, d.io, image, view, options);
    defer picture.deinit(d.gpa);
    if (d.phases) |p| p.mark("cpu: develop");
    try kernels.display.into(d.io, picture, .init(picture.width, picture.height, image.orientation, offset), out);
    if (d.phases) |p| p.mark("cpu: display");
}

/// `view` of `image` developed with `options` and brought back upright, `channels` of `bits`:
/// a picture to write. On the device when there is one and it can hold it, else on the CPU.
pub fn renderPicture(d: *Developer, image: raw.SensorImage, view: kernels.develop.View, options: kernels.develop.Options, bits: codec.Raster.Depth, channels: codec.Raster.Channels) (Error || error{InvalidImage})!codec.Raster.Owned {
    if (d.device) |*v| {
        v.pipeline.phases = d.phases;
        if (v.pipeline.renderView(d.gpa, image, view, options, bits, channels)) |picture| {
            return picture;
        } else |err| switch (err) {
            // Larger than the device takes at once: the CPU develops it.
            error.TooLarge, error.OutOfDeviceMemory => {},
            else => |e| return e,
        }
    }
    var developed = try kernels.develop.developView(d.gpa, d.io, image, view, options);
    defer developed.deinit(d.gpa);
    if (d.phases) |p| p.mark("cpu: develop");
    return codec.Raster.quantize(d.gpa, d.io, developed, bits, channels, image.orientation) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.InvalidImage,
    };
}

/// AgX's range for `image` developed with `options` (`kernels.develop.autoRange`), its scene
/// made on the device when there is one.
pub fn autoRange(d: *Developer, image: raw.SensorImage, options: kernels.develop.Options) Error!kernels.agx.Range {
    const v = if (d.device) |*v| v else return kernels.develop.autoRange(d.gpa, d.io, image, options);
    v.pipeline.phases = d.phases;
    var scene = v.pipeline.scene(d.gpa, image, try kernels.develop.rangeView(image, options.crop), options) catch |err| switch (err) {
        error.TooLarge, error.OutOfDeviceMemory => return kernels.develop.autoRange(d.gpa, d.io, image, options),
        else => |e| return e,
    };
    defer scene.deinit(d.gpa);
    const r = try kernels.agx.autoRange(d.gpa, d.io, scene, options.look);
    if (d.phases) |p| p.mark("cpu: range read");
    return r;
}

/// A copy of `layer`'s colours, as words `0xRRGGBB` without the clipping marks (owned).
pub fn colours(d: *Developer, layer: canvas.Layer) Error![]u32 {
    const n = @as(usize, layer.want.width) * layer.want.height;
    const out = try d.gpa.alloc(u32, n);
    errdefer d.gpa.free(out);
    if (d.device) |*v| {
        try v.context.download(v.store.?, @as(u64, layer.offset) * 4, std.mem.sliceAsBytes(out));
    } else @memcpy(out, d.host[layer.offset..][0..n]);
    for (out) |*w| w.* &= 0xffffff;
    return out;
}

/// What a preview tells about the picture: its clipped shares and the scopes of what the
/// screen shows.
pub const Reading = struct {
    shares: canvas.Shares,
    /// Owned; null for an empty layer.
    scopes: ?*scopes.Data = null,
    /// The picture made small (owned; null for an empty layer).
    thumb: ?Thumb = null,

    pub fn deinit(r: *Reading, gpa: Allocator) void {
        if (r.scopes) |s| gpa.destroy(s);
        if (r.thumb) |*t| t.deinit(gpa);
        r.* = undefined;
    }
};

/// A small copy of a preview, kept with a photo whose RAW is let go, and shown at once when it
/// comes back: words as the screen's, without the clipping marks.
pub const Thumb = struct {
    words: []u32,
    width: u32,
    height: u32,
    /// What it shows of the picture (all of it, from a preview).
    region: canvas.Region,

    /// The longest side.
    pub const side = 512;

    pub fn deinit(t: *Thumb, gpa: Allocator) void {
        gpa.free(t.words);
        t.* = undefined;
    }

    /// `words` (`width` × `height`, the picture's `region`) averaged down to fit `side`.
    pub fn of(gpa: Allocator, words: []const u32, width: u32, height: u32, region: canvas.Region) Allocator.Error!Thumb {
        std.debug.assert(words.len == @as(usize, width) * height and width > 0 and height > 0);
        const long = @max(width, height);
        const tw: u32 = if (long <= side) width else @max(1, @as(u32, @intCast(@as(u64, width) * side / long)));
        const th: u32 = if (long <= side) height else @max(1, @as(u32, @intCast(@as(u64, height) * side / long)));
        const out = try gpa.alloc(u32, @as(usize, tw) * th);
        for (0..th) |y| {
            const y0 = y * height / th;
            const y1 = @max(y0 + 1, (y + 1) * height / th);
            for (0..tw) |x| {
                const x0 = x * width / tw;
                const x1 = @max(x0 + 1, (x + 1) * width / tw);
                var sum: [3]u64 = @splat(0);
                for (y0..y1) |sy| for (words[sy * width ..][x0..x1]) |w| {
                    sum[0] += (w >> 16) & 0xff;
                    sum[1] += (w >> 8) & 0xff;
                    sum[2] += w & 0xff;
                };
                const n: u64 = (y1 - y0) * (x1 - x0);
                var px: u32 = 0;
                for (sum) |s| px = (px << 8) | @as(u32, @intCast((s + n / 2) / n));
                out[y * tw + x] = px;
            }
        }
        return .{ .words = out, .width = tw, .height = th, .region = region };
    }
};

/// Puts `thumb` into `slot`, a layer of the photos the canvas can draw until a develop takes
/// its place. On the GPU it is uploaded; the slot must be one no develop is writing.
pub fn show(d: *Developer, slot: Slot, thumb: Thumb) Error!canvas.Layer {
    std.debug.assert(slot < slots);
    if (thumb.words.len > d.slot_words) return error.OutOfBounds;
    const offset = @as(u32, slot) * d.slot_words;
    if (d.device) |*v| {
        try v.context.upload(v.store.?, @as(u64, offset) * 4, std.mem.sliceAsBytes(thumb.words));
    } else @memcpy(d.host[offset..][0..thumb.words.len], thumb.words);
    defer d.next_thumb_stamp += 1;
    return .{ .offset = offset, .want = .{ .region = thumb.region, .width = thumb.width, .height = thumb.height }, .stamp = d.next_thumb_stamp };
}

/// Reads `layer`'s pixels: the share marked near white and near black, the scopes, and a
/// thumbnail. On the GPU its words are read back (a preview: a few MB).
pub fn read(d: *Developer, layer: canvas.Layer) Error!Reading {
    var out: Reading = .{ .shares = .{ .highlights = 0, .shadows = 0 } };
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
    }
    const total: f64 = @floatFromInt(n);
    out.shares = .{ .highlights = @as(f64, @floatFromInt(high)) / total, .shadows = @as(f64, @floatFromInt(low)) / total };
    const data = try d.gpa.create(scopes.Data);
    errdefer d.gpa.destroy(data);
    if (d.phases) |p| p.mark("read: back, clipping");
    data.count(words, layer.want.width, layer.want.height);
    if (d.phases) |p| p.mark("read: scopes");
    out.thumb = try .of(d.gpa, words, layer.want.width, layer.want.height, layer.want.region);
    out.scopes = data;
    return out;
}
