//! A frame of the interface from draw calls: `begin`, then rectangles, lines, text and images
//! (each clipped to the innermost `pushClip` box), then `end`. Calls are kept as commands,
//! sorted into tiles, and drawn by `bz_kernels.ui` on the CPU or on the GPU, with the same
//! pixel function. Coordinates are physical pixels, y down; colours `0xAARRGGBB`, sRGB-encoded,
//! straight alpha, blended on the encoded values. Nothing is allocated in a frame like the
//! one before: lists keep their size.

const std = @import("std");
const Allocator = std.mem.Allocator;
const font = @import("bz_font");
const gpu = @import("bz_gpu");
const kernels = @import("bz_kernels");
const ui = kernels.ui;

const Renderer = @This();

pub const Error = Allocator.Error || gpu.Context.Error || error{Canceled};

pub const Options = struct {
    /// The glyph atlas: shared by every font and size in use.
    atlas_width: u16 = 1024,
    atlas_height: u16 = 1024,
};

/// Where a frame goes. `gpu`: the renderer records its work into `recording`, which the
/// caller submits (the presenter's `show`) before the next `begin`; no other work in that
/// recording may write the target. A frame whose glyphs overflow the atlas is drawn in parts,
/// the first ones submitted on their own.
pub const Target = union(enum) {
    cpu: Cpu,
    gpu: Gpu,

    pub const Cpu = struct {
        pixels: []u32,
        width: u32,
        height: u32,
        stride: u32,
    };

    pub const Gpu = struct {
        recording: *gpu.Recording,
        buffer: gpu.Buffer,
        offset: u32,
        stride: u32,
        width: u32,
        height: u32,
    };

    fn size(t: Target) [2]u32 {
        return switch (t) {
            inline else => |v| .{ v.width, v.height },
        };
    }
};

/// A rectangle in pixels, edges anywhere.
pub const Rect = struct {
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
};

/// Whole pixels: [x0, x1) × [y0, y1).
pub const Box = struct {
    x0: i32,
    y0: i32,
    x1: i32,
    y1: i32,

    pub fn intersect(a: Box, b: Box) Box {
        return .{ .x0 = @max(a.x0, b.x0), .y0 = @max(a.y0, b.y0), .x1 = @min(a.x1, b.x1), .y1 = @min(a.y1, b.y1) };
    }

    pub fn isEmpty(b: Box) bool {
        return b.x1 <= b.x0 or b.y1 <= b.y0;
    }
};

pub const Style = struct {
    color: u32,
    /// Round corners of this radius (pixels).
    radius: f32 = 0,
    /// Only an outline this wide, inside the rectangle; 0 fills it.
    border: f32 = 0,
};

/// A font and the number the glyph cache knows it by (one per font in use).
pub const Face = struct {
    font: *const font.Font,
    id: u8,
};

/// Where the photos are (`setPhotos`): pictures made by `bz_kernels.display` (upright words
/// with clipping marks), owned by the caller, which may write them between frames (a GPU
/// buffer: in work submitted and finished before the frame's). On the CPU, words in memory.
pub const Photos = union(enum) {
    cpu: []const u32,
    gpu: gpu.Buffer,

    fn words(p: Photos) u64 {
        return switch (p) {
            .cpu => |w| w.len,
            .gpu => |b| b.size / 4,
        };
    }
};

/// A photo among the `Photos`: its first word and its size.
pub const Photo = struct {
    offset: u32,
    width: u32,
    height: u32,
};

/// Which clipping marks a photo shows (`bz_kernels.display`).
pub const Marks = struct {
    highlights: bool = false,
    shadows: bool = false,
    /// As diagonal stripes rather than whole pixels of colour.
    stripes: bool = false,
};

/// An image kept by the renderer (`addImage`): valid until `clearImages`.
pub const Image = struct {
    offset: u32,
    width: u32,
    height: u32,
};

/// What the last frame did.
pub const Stats = struct {
    /// Commands kept, and dropped as invisible (outside their clip, empty, transparent).
    commands: u32 = 0,
    culled: u32 = 0,
    /// Parts the frame was drawn in (more than one when the atlas filled up).
    batches: u32 = 0,
    /// Entries of the tiles' lists, all parts.
    binned: u64 = 0,
};

const Frame = struct {
    target: Target,
    background: u32,
    load: bool = false,
    /// Words of `store` kept past the frame (images added before it).
    kept: usize = 0,
};

const Device = struct {
    context: *gpu.Context,
    kernel: gpu.Kernel,
    cmds: ?gpu.Buffer = null,
    bins: ?gpu.Buffer = null,
    atlas: gpu.Buffer,
    images: ?gpu.Buffer = null,
    /// Words of `store` already in `images`.
    images_sent: usize = 0,
    /// The atlas must be sent whole (new buffer).
    atlas_stale: bool = true,

    fn deinit(d: *Device) void {
        d.kernel.deinit(d.context);
        inline for (.{ &d.cmds, &d.bins, &d.images }) |b| if (b.*) |*v| v.deinit(d.context);
        d.atlas.deinit(d.context);
    }
};

gpa: Allocator,
io: std.Io,
cache: font.Cache,
device: ?Device = null,
cmds: std.ArrayList(u32) = .empty,
clips: std.ArrayList(Box) = .empty,
/// Per tile while sorting: commands, then where its list is filled next.
counts: std.ArrayList(u32) = .empty,
/// Per tile: its first command (one drawn over the whole tile, opaque, hides those before).
starts: std.ArrayList(u32) = .empty,
bins: std.ArrayList(u32) = .empty,
/// Every image's pixels, one after the other.
store: std.ArrayList(u32) = .empty,
photos: ?Photos = null,
frame: ?Frame = null,
stats: Stats = .{},

/// A renderer that draws with the CPU.
pub fn init(gpa: Allocator, io: std.Io, options: Options) Allocator.Error!Renderer {
    return .{ .gpa = gpa, .io = io, .cache = try .init(gpa, options.atlas_width, options.atlas_height) };
}

/// A renderer that draws with `context`'s device (which must outlive it); its targets are
/// GPU buffers.
pub fn initGpu(gpa: Allocator, io: std.Io, context: *gpu.Context, options: Options) Error!Renderer {
    var r = try init(gpa, io, options);
    errdefer r.deinit();
    var kernel = try gpu.Kernel.init(context, kernels.spirv.ui, .{ .buffers = 6, .push_bytes = @sizeOf(ui.Push) });
    errdefer kernel.deinit(context);
    const atlas = try gpu.Buffer.init(context, r.cache.pixels.len, .{ .storage_buffer = true }, .host);
    r.device = .{ .context = context, .kernel = kernel, .atlas = atlas };
    return r;
}

pub fn deinit(r: *Renderer) void {
    if (r.device) |*d| d.deinit();
    r.cache.deinit();
    inline for (.{ &r.cmds, &r.clips, &r.counts, &r.starts, &r.bins, &r.store }) |l| l.deinit(r.gpa);
    r.* = undefined;
}

/// Starts a frame on `target` (on the GPU: a buffer target; on the CPU: pixels), every pixel
/// `background` (opaque) where nothing is drawn.
pub fn begin(r: *Renderer, target: Target, background: u32) void {
    std.debug.assert(r.frame == null);
    std.debug.assert((target == .gpu) == (r.device != null));
    const size = target.size();
    std.debug.assert(size[0] <= ui.max_side and size[1] <= ui.max_side);
    switch (target) {
        .cpu => |c| std.debug.assert(c.height == 0 or c.pixels.len >= (c.height - 1) * @as(usize, c.stride) + c.width),
        .gpu => |g| std.debug.assert(g.height == 0 or g.buffer.size >= ((g.height - 1) * @as(u64, g.stride) + g.width + g.offset) * 4),
    }
    r.frame = .{ .target = target, .background = 0xff000000 | background, .kept = r.store.items.len };
    r.cmds.clearRetainingCapacity();
    r.clips.clearRetainingCapacity();
    r.stats = .{};
}

/// Draws what is left and ends the frame (on the GPU: recorded, for the caller to submit).
pub fn end(r: *Renderer) Error!void {
    defer {
        // The frame's own images are forgotten.
        const kept = r.frame.?.kept;
        r.store.shrinkRetainingCapacity(kept);
        if (r.device) |*d| d.images_sent = @min(d.images_sent, kept);
        r.frame = null;
    }
    std.debug.assert(r.clips.items.len == 0);
    try r.drawBatch(true);
}

/// Narrows the clip to `box` (within the current one) until `popClip`.
pub fn pushClip(r: *Renderer, box: Box) Allocator.Error!void {
    try r.clips.append(r.gpa, box.intersect(r.clip()));
}

pub fn popClip(r: *Renderer) void {
    _ = r.clips.pop().?;
}

/// The current clip: the innermost box, or the whole frame.
pub fn clip(r: *const Renderer) Box {
    if (r.clips.items.len > 0) return r.clips.items[r.clips.items.len - 1];
    const size = r.frame.?.target.size();
    return .{ .x0 = 0, .y0 = 0, .x1 = @intCast(size[0]), .y1 = @intCast(size[1]) };
}

pub fn rect(r: *Renderer, area: Rect, style: Style) Allocator.Error!void {
    if (!finite(.{ area.x0, area.y0, area.x1, area.y1, style.radius, style.border })) return r.cull();
    // Far past any frame, so nothing visible changes, and near enough that the kernel's
    // sums stay finite (an infinity there is a NaN, which the CPU and a device may round
    // apart).
    const lim: f32 = 1 << 20;
    const x0 = std.math.clamp(area.x0, -lim, lim);
    const y0 = std.math.clamp(area.y0, -lim, lim);
    const x1 = std.math.clamp(area.x1, -lim, lim);
    const y1 = std.math.clamp(area.y1, -lim, lim);
    const radius = std.math.clamp(style.radius, -lim, lim);
    const border = std.math.clamp(style.border, 0, lim);
    try r.emit(.rect, outer(x0, y0, x1, y1, 0), style.color, &.{
        @bitCast(x0),     @bitCast(y0),     @bitCast(x1), @bitCast(y1),
        @bitCast(radius), @bitCast(border),
    });
}

/// A segment from (`ax`, `ay`) to (`bx`, `by`), `width` pixels wide, with round ends.
pub fn line(r: *Renderer, ax: f32, ay: f32, bx: f32, by: f32, width: f32, color: u32) Allocator.Error!void {
    if (!finite(.{ ax, ay, bx, by, width }) or width <= 0) return r.cull();
    const pad = @max(width, 1) * 0.5 + 1;
    try r.emit(.line, outer(@min(ax, bx), @min(ay, by), @max(ax, bx), @max(ay, by), pad), color, &.{
        @bitCast(ax), @bitCast(ay), @bitCast(bx), @bitCast(by), @bitCast(width),
    });
}

/// Keeps a copy of an image of `width` × `height` pixels (`0xAARRGGBB`, straight alpha).
pub fn addImage(r: *Renderer, width: u32, height: u32, pixels: []const u32) Allocator.Error!Image {
    std.debug.assert(width > 0 and height > 0 and width <= ui.max_side and height <= ui.max_side);
    std.debug.assert(pixels.len == @as(usize, width) * height);
    if (r.store.items.len + pixels.len > std.math.maxInt(u32)) return error.OutOfMemory;
    const offset: u32 = @intCast(r.store.items.len);
    try r.store.appendSlice(r.gpa, pixels);
    return .{ .offset = offset, .width = width, .height = height };
}

/// Forgets every image (not in a frame).
pub fn clearImages(r: *Renderer) void {
    std.debug.assert(r.frame == null);
    r.store.clearRetainingCapacity();
    if (r.device) |*d| d.images_sent = 0;
}

/// Where photos come from until the next call (not in a frame): `.gpu` with a renderer on the
/// GPU, `.cpu` with one on the CPU; null: none.
pub fn setPhotos(r: *Renderer, photos: ?Photos) void {
    std.debug.assert(r.frame == null);
    if (photos) |p| std.debug.assert((p == .gpu) == (r.device != null));
    r.photos = photos;
}

/// `part` of `p` (all of it if null), one of the photos, into the box at (`x`, `y`) of
/// `width` × `height`, nearest pixel, opaque, with the clipping `marks` asked for.
pub fn photo(r: *Renderer, p: Photo, part: ?Part, x: i32, y: i32, width: u32, height: u32, marks: Marks) Allocator.Error!void {
    const words = (r.photos orelse return r.cull()).words();
    const q = part orelse Part{ .x = 0, .y = 0, .width = p.width, .height = p.height };
    // A photo of the last develop and a draw of the frame before can disagree for a frame:
    // what lies outside the photos is not drawn.
    if (q.width == 0 or q.height == 0 or @as(u64, q.x) + q.width > p.width or @as(u64, q.y) + q.height > p.height or
        @as(u64, p.offset) + @as(u64, p.width) * p.height > words) return r.cull();
    if (width == 0 or height == 0 or width > ui.max_side or height > ui.max_side) return r.cull();
    const box: Box = .{ .x0 = x, .y0 = y, .x1 = x +| @as(i32, @intCast(width)), .y1 = y +| @as(i32, @intCast(height)) };
    const show = @as(u32, if (marks.highlights) ui.show_highlights else 0) | @as(u32, if (marks.shadows) ui.show_shadows else 0) |
        @as(u32, if (marks.stripes) ui.show_stripes else 0);
    try r.emit(.photo, box, 0xff000000 | show, &.{
        @bitCast(x),                    @bitCast(y), width,   height,
        p.offset + q.y * p.width + q.x, p.width,     q.width, q.height,
    });
}

/// The part of an image to draw, in its pixels.
pub const Part = struct {
    x: u32,
    y: u32,
    width: u32,
    height: u32,
};

/// `part` of `image` (all of it if null) into the box at (`x`, `y`) of `width` × `height`,
/// nearest pixel, `opacity` 0-255.
pub fn image(r: *Renderer, img: Image, part: ?Part, x: i32, y: i32, width: u32, height: u32, opacity: u8) Allocator.Error!void {
    const p = part orelse Part{ .x = 0, .y = 0, .width = img.width, .height = img.height };
    std.debug.assert(p.width > 0 and p.height > 0 and p.x + p.width <= img.width and p.y + p.height <= img.height);
    if (width == 0 or height == 0 or width > ui.max_side or height > ui.max_side) return r.cull();
    const box: Box = .{ .x0 = x, .y0 = y, .x1 = x +| @as(i32, @intCast(width)), .y1 = y +| @as(i32, @intCast(height)) };
    try r.emit(.image, box, @as(u32, opacity) << 24, &.{
        @bitCast(x),                        @bitCast(y), width,   height,
        img.offset + p.y * img.width + p.x, img.width,   p.width, p.height,
    });
}

/// An image of `width` × `height` pixels (`0xAARRGGBB`, straight alpha) drawn into the box at
/// (`x`, `y`) of `box_width` × `box_height`, nearest pixel; kept for this frame only.
pub fn imageOnce(r: *Renderer, width: u32, height: u32, pixels: []const u32, x: i32, y: i32, box_width: u32, box_height: u32) Allocator.Error!void {
    std.debug.assert(r.frame != null);
    if (width == 0 or height == 0 or width > ui.max_side or height > ui.max_side or pixels.len != @as(usize, width) * height) return r.cull();
    const img = try r.addImage(width, height, pixels);
    try r.image(img, null, x, y, box_width, box_height, 255);
}

/// A bitmap of the glyph atlas at (`x`, `y`) (its top-left pixel), as coverage of `color`.
fn glyph(r: *Renderer, slot: font.Cache.Slot, x: i32, y: i32, color: u32) Allocator.Error!void {
    if (slot.width == 0 or slot.height == 0) return;
    const box: Box = .{ .x0 = x, .y0 = y, .x1 = x +| @as(i32, slot.width), .y1 = y +| @as(i32, slot.height) };
    try r.emit(.glyph, box, color, &.{ @bitCast(x), @bitCast(y), slot.x, slot.y });
}

/// One line of text, its pen starting at `x` on the baseline `y`, `px` pixels per em; returns
/// where the pen ends. Glyphs land on quarter pixels across and whole pixels down.
pub fn text(r: *Renderer, face: Face, px: f32, x: f32, y: f32, s: []const u8, color: u32) Error!f32 {
    if (!finite(.{ x, y, px })) {
        r.cull();
        return x;
    }
    const base: i32 = @intFromFloat(@floor(std.math.clamp(y, -1e6, 1e6) + 0.5));
    var run = font.layout.run(face.font, px, s);
    while (run.next()) |placed| {
        const pen = font.Cache.snap(x + placed.x);
        const slot = r.cache.get(face.font, face.id, placed.glyph, px, pen.subpixel) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.AtlasFull => blk: {
                // Draw what uses the atlas now, then start it again.
                try r.drawBatch(false);
                r.cache.reset();
                break :blk r.cache.get(face.font, face.id, placed.glyph, px, pen.subpixel) catch |e| switch (e) {
                    error.OutOfMemory => return error.OutOfMemory,
                    // Larger than the whole atlas.
                    error.AtlasFull => continue,
                };
            },
        };
        try r.glyph(slot, pen.pixel +| slot.left, base +| slot.top, color);
    }
    return x + run.pen;
}

/// A shape (the logo) drawn like a glyph: its origin at (`x`, `y`), `px` pixels per its
/// `units_per_em`, in `color`.
pub fn shape(r: *Renderer, sh: *const font.Font.Shape, px: f32, x: f32, y: f32, color: u32) Error!void {
    if (!finite(.{ x, y, px })) {
        r.cull();
        return;
    }
    const base: i32 = @intFromFloat(@floor(std.math.clamp(y, -1e6, 1e6) + 0.5));
    const pen = font.Cache.snap(x);
    const slot = r.cache.getShape(sh, px, pen.subpixel) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.AtlasFull => blk: {
            try r.drawBatch(false);
            r.cache.reset();
            break :blk r.cache.getShape(sh, px, pen.subpixel) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.AtlasFull => return,
            };
        },
    };
    try r.glyph(slot, pen.pixel +| slot.left, base +| slot.top, color);
}

fn finite(values: anytype) bool {
    inline for (values) |v| if (!std.math.isFinite(v)) return false;
    return true;
}

fn cull(r: *Renderer) void {
    r.stats.culled += 1;
}

/// The whole pixels a shape from (x0, y0) to (x1, y1) may touch, `pad` more each side.
fn outer(x0: f32, y0: f32, x1: f32, y1: f32, pad: f32) Box {
    const lim = 1 << 20;
    return .{
        .x0 = @intFromFloat(@floor(std.math.clamp(x0 - pad, -lim, lim))),
        .y0 = @intFromFloat(@floor(std.math.clamp(y0 - pad, -lim, lim))),
        .x1 = @intFromFloat(@ceil(std.math.clamp(x1 + pad, -lim, lim))),
        .y1 = @intFromFloat(@ceil(std.math.clamp(y1 + pad, -lim, lim))),
    };
}

fn emit(r: *Renderer, kind: ui.Kind, bounds: Box, color: u32, args: []const u32) Allocator.Error!void {
    std.debug.assert(r.frame != null);
    const box = bounds.intersect(r.clip());
    if (box.isEmpty() or color >> 24 == 0) return r.cull();
    const words = try r.cmds.addManyAsSlice(r.gpa, ui.words);
    @memset(words, 0);
    words[ui.at.kind] = @backingInt(kind);
    // Inside the frame, so between 0 and `max_side`.
    words[ui.at.box0] = @as(u32, @intCast(box.x0)) | @as(u32, @intCast(box.y0)) << 16;
    words[ui.at.box1] = @as(u32, @intCast(box.x1)) | @as(u32, @intCast(box.y1)) << 16;
    words[ui.at.color] = color;
    @memcpy(words[ui.at.args..][0..args.len], args);
    r.stats.commands += 1;
}

/// Whether command `c` paints every pixel of `box` opaque.
fn hides(cmd: []const u32, box: Box) bool {
    if (cmd[ui.at.kind] == @backingInt(ui.Kind.photo)) {
        // Opaque over all of its box.
        const b0 = cmd[ui.at.box0];
        const b1 = cmd[ui.at.box1];
        return (b0 & 0xffff) <= box.x0 and (b0 >> 16) <= box.y0 and (b1 & 0xffff) >= box.x1 and (b1 >> 16) >= box.y1;
    }
    if (cmd[ui.at.kind] != @backingInt(ui.Kind.rect) or cmd[ui.at.color] >> 24 != 255) return false;
    const a = cmd[ui.at.args..];
    const radius: f32 = @bitCast(a[4]);
    const border: f32 = @bitCast(a[5]);
    if (radius > 0 or border > 0) return false;
    const x0: f32 = @bitCast(a[0]);
    const y0: f32 = @bitCast(a[1]);
    const x1: f32 = @bitCast(a[2]);
    const y1: f32 = @bitCast(a[3]);
    const b0 = cmd[ui.at.box0];
    const b1 = cmd[ui.at.box1];
    const inside = (b0 & 0xffff) <= box.x0 and (b0 >> 16) <= box.y0 and (b1 & 0xffff) >= box.x1 and (b1 >> 16) >= box.y1;
    return inside and x0 <= @as(f32, @floatFromInt(box.x0)) and y0 <= @as(f32, @floatFromInt(box.y0)) and
        x1 >= @as(f32, @floatFromInt(box.x1)) and y1 >= @as(f32, @floatFromInt(box.y1));
}

/// Sorts the commands into the tiles of a `width` × `height` frame (`bins`: see `ui.pixel`).
fn sort(r: *Renderer, width: u32, height: u32) Allocator.Error!u32 {
    const tiles_x = (width + ui.tile - 1) / ui.tile;
    const tiles_y = (height + ui.tile - 1) / ui.tile;
    const n = tiles_x * tiles_y;
    try r.counts.resize(r.gpa, n);
    try r.starts.resize(r.gpa, n);
    @memset(r.counts.items, 0);
    @memset(r.starts.items, 0);
    const count: u32 = @intCast(r.cmds.items.len / ui.words);
    for (0..count) |i| {
        const cmd = r.cmds.items[i * ui.words ..][0..ui.words];
        const t = tileRange(cmd);
        for (t.y0..t.y1) |ty| for (t.x0..t.x1) |tx| {
            const at = ty * tiles_x + tx;
            const box: Box = .{
                .x0 = @intCast(tx * ui.tile),
                .y0 = @intCast(ty * ui.tile),
                .x1 = @intCast(@min((tx + 1) * ui.tile, width)),
                .y1 = @intCast(@min((ty + 1) * ui.tile, height)),
            };
            if (hides(cmd, box)) {
                r.starts.items[at] = @intCast(i);
                r.counts.items[at] = 1;
            } else r.counts.items[at] += 1;
        };
    }
    var total: u64 = n + 1;
    for (r.counts.items) |c| total += c;
    if (total > std.math.maxInt(u32)) return error.OutOfMemory;
    try r.bins.resize(r.gpa, @intCast(total));
    var next: u32 = n + 1;
    for (r.counts.items, 0..) |*c, at| {
        r.bins.items[at] = next;
        next += c.*;
        c.* = r.bins.items[at];
    }
    r.bins.items[n] = next;
    for (0..count) |i| {
        const cmd = r.cmds.items[i * ui.words ..][0..ui.words];
        const t = tileRange(cmd);
        for (t.y0..t.y1) |ty| for (t.x0..t.x1) |tx| {
            const at = ty * tiles_x + tx;
            if (i < r.starts.items[at]) continue;
            r.bins.items[r.counts.items[at]] = @intCast(i);
            r.counts.items[at] += 1;
        };
    }
    r.stats.binned += total - n - 1;
    return tiles_x;
}

const TileRange = struct { x0: usize, y0: usize, x1: usize, y1: usize };

fn tileRange(cmd: []const u32) TileRange {
    const b0 = cmd[ui.at.box0];
    const b1 = cmd[ui.at.box1];
    return .{
        .x0 = (b0 & 0xffff) / ui.tile,
        .y0 = (b0 >> 16) / ui.tile,
        .x1 = ((b1 & 0xffff) + ui.tile - 1) / ui.tile,
        .y1 = ((b1 >> 16) + ui.tile - 1) / ui.tile,
    };
}

/// Draws the commands so far into the target and empties the list. The last part goes into
/// the frame's recording; earlier ones are submitted at once.
fn drawBatch(r: *Renderer, last: bool) Error!void {
    const frame = &r.frame.?;
    const size = frame.target.size();
    // A part with nothing in it changes nothing, unless it is the first (the background).
    if (frame.load and r.cmds.items.len == 0) return;
    if (size[0] == 0 or size[1] == 0) {
        r.cmds.clearRetainingCapacity();
        return;
    }
    const tiles_x = try r.sort(size[0], size[1]);
    var push: ui.Push = .{
        .width = size[0],
        .height = size[1],
        .offset = 0,
        .stride = size[0],
        .tiles_x = tiles_x,
        .background = frame.background,
        .load = @intFromBool(frame.load),
        .atlas_width = r.cache.width,
    };
    switch (frame.target) {
        .cpu => |c| {
            push.stride = c.stride;
            const photos: []const u32 = if (r.photos) |p| p.cpu else &.{};
            try ui.draw(r.io, c.pixels, push, r.cmds.items, r.bins.items, r.cache.words(), r.store.items, photos);
            _ = r.cache.takeDirty();
        },
        .gpu => |g| {
            push.offset = g.offset;
            push.stride = g.stride;
            try r.send();
            const d = &r.device.?;
            // With no photos, a buffer nothing reads stands in for them.
            const photos = if (r.photos) |p| p.gpu else d.images.?;
            try d.kernel.bind(d.context, 0, &.{ g.buffer, d.cmds.?, d.bins.?, d.atlas, d.images.?, photos });
            const groups: [3]u32 = .{ tiles_x * push.tilesY(), 1, 1 };
            if (last) {
                try g.recording.dispatch(&d.kernel, 0, std.mem.asBytes(&push), groups);
            } else {
                try d.kernel.dispatch(d.context, std.mem.asBytes(&push), groups);
            }
        },
    }
    r.stats.batches += 1;
    r.cmds.clearRetainingCapacity();
    frame.load = true;
}

/// Puts the commands, tiles, atlas changes and new images where the device reads them.
fn send(r: *Renderer) Error!void {
    const d = &r.device.?;
    _ = try fit(d.context, &d.cmds, r.cmds.items.len * 4);
    @memcpy(d.cmds.?.items(u32)[0..r.cmds.items.len], r.cmds.items);
    _ = try fit(d.context, &d.bins, r.bins.items.len * 4);
    @memcpy(d.bins.?.items(u32)[0..r.bins.items.len], r.bins.items);
    if (try fit(d.context, &d.images, r.store.items.len * 4)) d.images_sent = 0;
    if (r.store.items.len > d.images_sent) {
        @memcpy(d.images.?.items(u32)[d.images_sent..r.store.items.len], r.store.items[d.images_sent..]);
        d.images_sent = r.store.items.len;
    }
    const dirty = r.cache.takeDirty();
    if (d.atlas_stale) {
        @memcpy(d.atlas.bytes, r.cache.pixels);
        d.atlas_stale = false;
    } else if (dirty) |rows| {
        const from = @as(usize, rows.y) * r.cache.width;
        const to = (@as(usize, rows.y) + rows.height) * r.cache.width;
        @memcpy(d.atlas.bytes[from..to], r.cache.pixels[from..to]);
    }
}

/// Makes `buffer` a host buffer of at least `bytes` (never empty); true if it is a new one.
fn fit(c: *gpu.Context, buffer: *?gpu.Buffer, bytes: usize) gpu.Context.Error!bool {
    if (buffer.*) |b| if (b.size >= bytes) return false;
    const size = std.math.ceilPowerOfTwo(u64, @max(bytes, 4096)) catch return error.TooLarge;
    const fresh = try gpu.Buffer.init(c, size, .{ .storage_buffer = true }, .host);
    if (buffer.*) |*b| b.deinit(c);
    buffer.* = fresh;
    return true;
}
