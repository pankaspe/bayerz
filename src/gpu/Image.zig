//! A picture on the device: RGBA `f32`, one `Pixel` per pixel, rows packed, as `core.Image`
//! has it, in a device buffer. The kernels work on these in place or from one to another, and
//! the picture comes back to the host only at the end.

const std = @import("std");
const core = @import("bz_core");
const vk = @import("vk.zig");
const Context = @import("Context.zig");
const Buffer = @import("Buffer.zig");

const Image = @This();

width: u32,
height: u32,
buffer: Buffer,

pub fn init(c: *Context, width: u32, height: u32) Context.Error!Image {
    if (width == 0 or height == 0) return error.EmptyBuffer;
    const bytes = @as(u64, width) * height * @sizeOf(core.Pixel);
    return .{
        .width = width,
        .height = height,
        .buffer = try Buffer.init(c, bytes, .{ .storage_buffer = true }, .device),
    };
}

pub fn deinit(i: *Image, c: *Context) void {
    i.buffer.deinit(c);
    i.* = undefined;
}

/// Sends the picture to the device. It must be the size this one was made with.
pub fn upload(i: Image, c: *Context, image: core.Image) Context.Error!void {
    if (image.width != i.width or image.height != i.height) return error.OutOfRange;
    try c.upload(i.buffer, 0, std.mem.sliceAsBytes(image.pixels));
}

/// Brings the picture back into `image` (the size this one was made with).
pub fn download(i: Image, c: *Context, image: core.Image) Context.Error!void {
    if (image.width != i.width or image.height != i.height) return error.OutOfRange;
    try c.download(i.buffer, 0, std.mem.sliceAsBytes(image.pixels));
}
