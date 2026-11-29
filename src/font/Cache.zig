//! Glyphs drawn once and kept in an atlas: one 8-bit coverage image holding every glyph in
//! use, each at its own size and quarter-pixel horizontal offset, a pixel of space around it.
//! Glyphs are packed in shelves (rows as tall as their tallest glyph). When the atlas is full
//! `get` says so; the caller draws what it has, calls `reset` and goes on, so a glyph never
//! moves under a frame that uses it. `dirty` is the part changed since `takeDirty`, for the
//! renderer to upload.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Font = @import("Font.zig");
const raster = @import("raster.zig");
const Cache = @This();

/// Horizontal positions kept per pixel.
pub const subpixels = 4;
const padding = 1;

pub const Error = error{
    OutOfMemory,
    /// No room left: draw, `reset`, ask again.
    AtlasFull,
};

/// A glyph in the atlas. A glyph with no outline (a space), or one that cannot be drawn
/// (a bad or too large glyph), is empty.
pub const Slot = struct {
    x: u16 = 0,
    y: u16 = 0,
    width: u16 = 0,
    height: u16 = 0,
    /// The bitmap's first column and row relative to the pen's pixel on the baseline (y down).
    left: i16 = 0,
    top: i16 = 0,
};

pub const Rect = struct {
    x: u16,
    y: u16,
    width: u16,
    height: u16,

    fn join(a: Rect, b: Rect) Rect {
        const x0 = @min(a.x, b.x);
        const y0 = @min(a.y, b.y);
        const x1 = @max(@as(u32, a.x) + a.width, @as(u32, b.x) + b.width);
        const y1 = @max(@as(u32, a.y) + a.height, @as(u32, b.y) + b.height);
        return .{ .x = x0, .y = y0, .width = @intCast(x1 - x0), .height = @intCast(y1 - y0) };
    }
};

/// A pen position split into the pixel it falls in and a quarter of a pixel.
pub const Snapped = struct {
    pixel: i32,
    subpixel: u8,
};

pub fn snap(x: f32) Snapped {
    const q = @floor(std.math.clamp(x, -1e8, 1e8) * subpixels);
    const qi: i32 = @intFromFloat(q);
    return .{ .pixel = @divFloor(qi, subpixels), .subpixel = @intCast(@mod(qi, subpixels)) };
}

const Key = struct {
    face: u8,
    subpixel: u8,
    glyph: Font.GlyphId,
    /// Size in 64ths of a pixel per em.
    size: u32,
};

const Shelf = struct {
    y: u16,
    height: u16,
    x: u16,
};

gpa: Allocator,
width: u16,
height: u16,
/// `width` × `height` coverage bytes, rows of `width`; padded to whole words, for a renderer
/// to read four at a time (`words`).
pixels: []align(4) u8,
slots: std.AutoHashMapUnmanaged(Key, Slot) = .empty,
shelves: std.ArrayList(Shelf) = .empty,
outline: Font.Outline = .{},
rasterizer: raster.Rasterizer = .{},
dirty: ?Rect = null,
/// Glyphs that could not be drawn and were kept empty.
bad_glyphs: u32 = 0,

pub fn init(gpa: Allocator, width: u16, height: u16) Allocator.Error!Cache {
    std.debug.assert(width > 2 * padding and height > 2 * padding);
    const size = (@as(usize, width) * height + 3) / 4 * 4;
    const pixels = try gpa.alignedAlloc(u8, .@"4", size);
    @memset(pixels, 0);
    return .{ .gpa = gpa, .width = width, .height = height, .pixels = pixels };
}

pub fn deinit(c: *Cache) void {
    c.gpa.free(c.pixels);
    c.slots.deinit(c.gpa);
    c.shelves.deinit(c.gpa);
    c.outline.deinit(c.gpa);
    c.rasterizer.deinit(c.gpa);
    c.* = undefined;
}

/// The atlas as little-endian words: byte `i` is bits `8 * (i % 4)` of word `i / 4`.
pub fn words(c: *const Cache) []const u32 {
    return std.mem.bytesAsSlice(u32, c.pixels);
}

/// Empties the atlas: every slot given out so far is gone.
pub fn reset(c: *Cache) void {
    c.slots.clearRetainingCapacity();
    c.shelves.clearRetainingCapacity();
    @memset(c.pixels, 0);
    c.dirty = .{ .x = 0, .y = 0, .width = c.width, .height = c.height };
}

/// The part of the atlas changed since the last call.
pub fn takeDirty(c: *Cache) ?Rect {
    defer c.dirty = null;
    return c.dirty;
}

/// Glyph `glyph` of `font` (called `face` by the caller: one number per font it uses) at
/// `px` pixels per em, its pen `subpixel` quarters right of a pixel's edge.
pub fn get(c: *Cache, font: *const Font, face: u8, glyph: Font.GlyphId, px: f32, subpixel: u8) Error!Slot {
    std.debug.assert(subpixel < subpixels);
    const size: u32 = @intFromFloat(@round(std.math.clamp(px, 0, 1 << 16) * 64));
    const key: Key = .{ .face = face, .subpixel = subpixel, .glyph = glyph, .size = size };
    if (c.slots.get(key)) |slot| return slot;
    try c.slots.ensureUnusedCapacity(c.gpa, 1);
    const slot = try c.draw(font, key);
    c.slots.putAssumeCapacity(key, slot);
    return slot;
}

/// The face number shapes are kept under: a caller's fonts use the others.
pub const shape_face = 255;

/// `shape` at `px` pixels per em (`units_per_em` units), like a glyph.
pub fn getShape(c: *Cache, shape: *const Font.Shape, px: f32, subpixel: u8) Error!Slot {
    std.debug.assert(subpixel < subpixels);
    const size: u32 = @intFromFloat(@round(std.math.clamp(px, 0, 1 << 16) * 64));
    const key: Key = .{ .face = shape_face, .subpixel = subpixel, .glyph = shape.id, .size = size };
    if (c.slots.get(key)) |slot| return slot;
    try c.slots.ensureUnusedCapacity(c.gpa, 1);
    const slot = try c.drawContours(shape.contours, @as(f32, @floatFromInt(size)) / 64 / shape.units_per_em, key);
    c.slots.putAssumeCapacity(key, slot);
    return slot;
}

fn draw(c: *Cache, font: *const Font, key: Key) Error!Slot {
    std.debug.assert(key.face != shape_face);
    font.outline(c.gpa, key.glyph, &c.outline) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.BadGlyph, error.TooDeep, error.TooManyPoints => {
            c.bad_glyphs +|= 1;
            return .{};
        },
    };
    return c.drawContours(c.outline.contours(), font.scaleFor(@as(f32, @floatFromInt(key.size)) / 64), key);
}

fn drawContours(c: *Cache, contours: Font.Contours, scale: f32, key: Key) Error!Slot {
    if (contours.points.len == 0) return .{};
    const dx = @as(f32, @floatFromInt(key.subpixel)) / subpixels;
    // Measured first: a glyph larger than the atlas is never drawn.
    const box = raster.measure(contours, scale, dx) catch {
        c.bad_glyphs +|= 1;
        return .{};
    };
    const w = box.width + 2 * padding;
    const h = box.height + 2 * padding;
    if (w > c.width or h > c.height or
        box.left < std.math.minInt(i16) or box.left > std.math.maxInt(i16) or
        box.top < std.math.minInt(i16) or box.top > std.math.maxInt(i16))
    {
        c.bad_glyphs +|= 1;
        return .{};
    }
    const at = try c.place(@intCast(w), @intCast(h));
    const bitmap = c.rasterizer.render(c.gpa, contours, scale, dx) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooLarge => unreachable, // measured above
    };
    const x = at[0] + padding;
    const y = at[1] + padding;
    for (0..bitmap.height) |row| {
        const src = bitmap.pixels[row * bitmap.width ..][0..bitmap.width];
        @memcpy(c.pixels[(y + row) * @as(usize, c.width) + x ..][0..bitmap.width], src);
    }
    const area: Rect = .{ .x = @intCast(at[0]), .y = @intCast(at[1]), .width = @intCast(w), .height = @intCast(h) };
    c.dirty = if (c.dirty) |d| d.join(area) else area;
    return .{
        .x = @intCast(x),
        .y = @intCast(y),
        .width = @intCast(bitmap.width),
        .height = @intCast(bitmap.height),
        .left = @intCast(bitmap.left),
        .top = @intCast(bitmap.top),
    };
}

/// Room for a `w`×`h` box: the shortest shelf it fits in, else a new shelf below the others.
fn place(c: *Cache, w: u16, h: u16) Error![2]usize {
    var best: ?*Shelf = null;
    for (c.shelves.items) |*s| {
        if (s.height < h or c.width - s.x < w) continue;
        if (best == null or s.height < best.?.height) best = s;
    }
    // A shelf much taller than the glyph wastes its height: open a new one if there is room.
    const bottom: u16 = if (c.shelves.items.len == 0) 0 else blk: {
        const last = c.shelves.items[c.shelves.items.len - 1];
        break :blk last.y + last.height;
    };
    const room = c.height - bottom >= h;
    if (best) |s| if (2 * @as(u32, s.height) <= 3 * @as(u32, h) or !room) {
        defer s.x += w;
        return .{ s.x, s.y };
    };
    if (!room) return error.AtlasFull;
    try c.shelves.append(c.gpa, .{ .y = bottom, .height = h, .x = w });
    return .{ 0, bottom };
}
