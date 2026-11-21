//! An RGBA `f32` image owned by its creator: linear, scene-referred, one `Pixel` per pixel,
//! rows packed one after the other (design_doc/architecture.md §7).
//! Pixels are 64-byte aligned: a cache line, and the widest SIMD register on x86.
//! A `View` is a non-owning window on a rectangle of an image.

const std = @import("std");
const Allocator = std.mem.Allocator;
const limits = @import("limits.zig");
const Rect = @import("Rect.zig");
const Pixel = @import("simd.zig").Pixel;
const Image = @This();

/// Alignment of the pixel buffer.
pub const alignment: std.mem.Alignment = .@"64";

/// Width in pixels, at least 1.
width: u32,
/// Height in pixels, at least 1.
height: u32,
/// `width` × `height` pixels, row after row.
pixels: []align(alignment.toByteUnits()) Pixel,

/// Why `init` failed.
pub const InitError = error{ ImageTooLarge, EmptyImage } || Allocator.Error;

/// A new image with undefined contents. Fails on an empty size or one over `limits`.
/// Free with `deinit`.
pub fn init(gpa: Allocator, width: u32, height: u32) InitError!Image {
    if (width == 0 or height == 0) return error.EmptyImage;
    if (width > limits.max_dimension or height > limits.max_dimension) return error.ImageTooLarge;
    const count = @as(u64, width) * height;
    if (count > limits.max_pixels) return error.ImageTooLarge;
    const pixels = try gpa.alignedAlloc(Pixel, alignment, @intCast(count));
    return .{ .width = width, .height = height, .pixels = pixels };
}

/// Frees the pixels; `gpa` must be the allocator given to `init`.
pub fn deinit(img: *Image, gpa: Allocator) void {
    gpa.free(img.pixels);
    img.* = undefined;
}

/// Row `y`, `width` pixels.
pub fn row(img: Image, y: u32) []Pixel {
    std.debug.assert(y < img.height);
    const start = @as(usize, y) * img.width;
    return img.pixels[start..][0..img.width];
}

/// The pixel at (`x`, `y`).
pub fn at(img: Image, x: u32, y: u32) *Pixel {
    std.debug.assert(x < img.width);
    return &img.row(y)[x];
}

/// The whole image as a rectangle at the origin.
pub fn bounds(img: Image) Rect {
    return .sized(img.width, img.height);
}

/// A view on the whole image.
pub fn view(img: Image) View {
    return .{ .width = img.width, .height = img.height, .stride = img.width, .pixels = img.pixels.ptr };
}

/// A view on `rect`, which must lie within the image.
pub fn subView(img: Image, rect: Rect) error{OutOfBounds}!View {
    return img.view().subView(rect);
}

/// A non-owning window on a rectangle of pixels; rows are `stride` pixels apart.
pub const View = struct {
    /// Width in pixels; 0 for an empty view.
    width: u32,
    /// Height in pixels; 0 for an empty view.
    height: u32,
    /// Distance between the starts of two rows, in pixels.
    stride: u32,
    /// The first pixel of the view.
    pixels: [*]Pixel,

    /// Row `y`, `width` pixels.
    pub fn row(v: View, y: u32) []Pixel {
        std.debug.assert(y < v.height);
        const start = @as(usize, y) * v.stride;
        return v.pixels[start..][0..v.width];
    }

    /// The pixel at (`x`, `y`).
    pub fn at(v: View, x: u32, y: u32) *Pixel {
        std.debug.assert(x < v.width);
        return &v.row(y)[x];
    }

    /// A view on `rect` of this view. An empty `rect` gives an empty view (0 × 0) at this
    /// view's origin, wherever `rect` is: the pointer never leaves the image.
    pub fn subView(v: View, rect: Rect) error{OutOfBounds}!View {
        if (rect.isEmpty()) return .{ .width = 0, .height = 0, .stride = v.stride, .pixels = v.pixels };
        if (!Rect.sized(v.width, v.height).contains(rect)) return error.OutOfBounds;
        const offset = @as(usize, rect.y) * v.stride + rect.x;
        return .{ .width = rect.width, .height = rect.height, .stride = v.stride, .pixels = v.pixels + offset };
    }

    /// Every pixel set to `value`.
    pub fn fill(v: View, value: Pixel) void {
        for (0..v.height) |y| @memset(v.row(@intCast(y)), value);
    }

    /// Copies `src` into this view; sizes must match. The views may overlap (two windows on
    /// the same image): rows are moved in the order that never overwrites unread pixels.
    pub fn copyFrom(dst: View, src: View) error{SizeMismatch}!void {
        if (dst.width != src.width or dst.height != src.height) return error.SizeMismatch;
        if (@intFromPtr(dst.pixels) > @intFromPtr(src.pixels)) {
            var y = dst.height;
            while (y > 0) {
                y -= 1;
                @memmove(dst.row(y), src.row(y));
            }
        } else {
            for (0..dst.height) |y| @memmove(dst.row(@intCast(y)), src.row(@intCast(y)));
        }
    }
};

const testing = std.testing;
const splat = @import("simd.zig").splat;

test "init checks size and limits" {
    try testing.expectError(error.EmptyImage, init(testing.allocator, 0, 10));
    try testing.expectError(error.ImageTooLarge, init(testing.allocator, limits.max_dimension + 1, 1));
    try testing.expectError(error.ImageTooLarge, init(testing.allocator, limits.max_dimension, limits.max_dimension));
}

test "pixels are aligned and addressable" {
    var img = try init(testing.allocator, 7, 5);
    defer img.deinit(testing.allocator);
    try testing.expect(std.mem.isAligned(@intFromPtr(img.pixels.ptr), 64));
    img.view().fill(splat(0));
    img.at(6, 4).* = splat(1);
    try testing.expectEqual(splat(1), img.pixels[img.pixels.len - 1]);
    try testing.expectEqual(@as(usize, 7), img.row(2).len);
}

test "sub views address the right pixels" {
    var img = try init(testing.allocator, 8, 6);
    defer img.deinit(testing.allocator);
    img.view().fill(splat(0));

    const v = try img.subView(.{ .x = 2, .y = 1, .width = 3, .height = 4 });
    v.fill(splat(1));
    const inner = try v.subView(.{ .x = 1, .y = 1, .width = 1, .height = 1 });
    inner.at(0, 0).* = splat(2);

    var sum: f32 = 0;
    for (img.pixels) |p| sum += p[0];
    try testing.expectEqual(@as(f32, 3 * 4 - 1 + 2), sum);
    try testing.expectEqual(splat(2), img.at(3, 2).*);
    try testing.expectEqual(splat(0), img.at(5, 1).*);
}

test "copyFrom handles overlapping views in both directions" {
    var img = try init(testing.allocator, 8, 3);
    defer img.deinit(testing.allocator);
    for (img.pixels, 0..) |*p, i| p.* = splat(@floatFromInt(i));
    const original = try testing.allocator.dupe(Pixel, img.pixels);
    defer testing.allocator.free(original);

    // Shift right and down by one: destination after source in memory.
    const src = try img.subView(.{ .x = 0, .y = 0, .width = 6, .height = 2 });
    const dst = try img.subView(.{ .x = 1, .y = 1, .width = 6, .height = 2 });
    try dst.copyFrom(src);
    for (0..2) |y| for (0..6) |x| {
        try testing.expectEqual(original[y * 8 + x], img.pixels[(y + 1) * 8 + x + 1]);
    };

    // And back: destination before source.
    @memcpy(img.pixels, original);
    try src.copyFrom(dst);
    for (0..2) |y| for (0..6) |x| {
        try testing.expectEqual(original[(y + 1) * 8 + x + 1], img.pixels[y * 8 + x]);
    };
}

test "empty sub views stay inside the image" {
    var img = try init(testing.allocator, 4, 4);
    defer img.deinit(testing.allocator);
    const v = try img.subView(.{ .x = 1_000_000, .y = 1_000_000, .width = 0, .height = 3 });
    try testing.expectEqual(@as(u32, 0), v.width);
    try testing.expectEqual(@as(u32, 0), v.height);
    try testing.expectEqual(@intFromPtr(img.pixels.ptr), @intFromPtr(v.pixels));
    v.fill(splat(1)); // no rows: touches nothing
}

test "sub views are bounds-checked" {
    var img = try init(testing.allocator, 4, 4);
    defer img.deinit(testing.allocator);
    try testing.expectError(error.OutOfBounds, img.subView(.{ .x = 2, .y = 0, .width = 3, .height = 1 }));
    try testing.expectError(error.OutOfBounds, img.subView(.{ .x = 0, .y = std.math.maxInt(u32), .width = 1, .height = 1 }));
}

test "View.copyFrom" {
    var a = try init(testing.allocator, 3, 3);
    defer a.deinit(testing.allocator);
    var b = try init(testing.allocator, 2, 2);
    defer b.deinit(testing.allocator);
    a.view().fill(splat(5));
    b.view().fill(splat(0));
    try b.view().copyFrom(try a.subView(.{ .x = 1, .y = 1, .width = 2, .height = 2 }));
    for (b.pixels) |p| try testing.expectEqual(splat(5), p);
    try testing.expectError(error.SizeMismatch, b.view().copyFrom(a.view()));
}
