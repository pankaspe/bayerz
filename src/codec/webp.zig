//! WebP writer, lossless: 8 bits, RGB (grey written as RGB). The container carries the picture
//! (`vp8l`), its ICC profile and its EXIF data.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Writer = Io.Writer;
const vp8l = @import("vp8l.zig");
const Raster = @import("Raster.zig");
const Color = @import("color.zig").Color;
const exif = @import("exif.zig");

/// The longest side a WebP holds.
pub const max_side = vp8l.max_side;

pub const Options = struct {
    color: Color = .untagged,
    /// Written in an EXIF chunk, the picture's size set from the raster.
    metadata: ?*const exif.Fields = null,
    /// Threads to use; null for one per CPU.
    threads: ?usize = null,
};

pub const Error = Raster.Error || Color.Error || exif.Error || Allocator.Error || Writer.Error || Io.Cancelable || error{
    /// WebP holds RGB only.
    CmykUnsupported,
    /// WebP holds 8 bits a sample only.
    DepthUnsupported,
    /// A side longer than `max_side`.
    SideTooLong,
};

pub fn encode(gpa: Allocator, io: Io, w: *Writer, raster: Raster, options: Options) Error!void {
    try raster.validate();
    if (raster.channels == .cmyk) return error.CmykUnsupported;
    if (raster.depth() != .@"8") return error.DepthUnsupported;
    if (@max(raster.width, raster.height) > max_side) return error.SideTooLong;
    try options.color.validate();
    const metadata = try exif.forRaster(gpa, options.metadata, raster, false);
    defer if (metadata) |m| gpa.free(m);
    // Without a profile a WebP is sRGB.
    const profile: ?[]const u8 = switch (options.color) {
        .icc => |i| i.data,
        .srgb, .untagged => null,
    };
    const picture = try vp8l.encode(gpa, io, raster, options.threads);
    defer gpa.free(picture);

    const extended = profile != null or metadata != null;
    var size: usize = 4 + chunkSize(picture.len);
    if (extended) size += chunkSize(10);
    if (profile) |p| size += chunkSize(p.len);
    if (metadata) |m| size += chunkSize(m.len);
    try w.writeAll("RIFF");
    try w.writeInt(u32, @intCast(size), .little);
    try w.writeAll("WEBP");
    if (extended) {
        var x: [10]u8 = @splat(0);
        x[0] = @as(u8, if (profile != null) 0x20 else 0) | @as(u8, if (metadata != null) 0x08 else 0);
        std.mem.writeInt(u24, x[4..7], @intCast(raster.width - 1), .little);
        std.mem.writeInt(u24, x[7..10], @intCast(raster.height - 1), .little);
        try writeChunk(w, "VP8X", &x);
    }
    if (profile) |p| try writeChunk(w, "ICCP", p);
    try writeChunk(w, "VP8L", picture);
    if (metadata) |m| try writeChunk(w, "EXIF", m);
}

/// A chunk's bytes, its header and the byte that makes it even.
fn chunkSize(len: usize) usize {
    return 8 + len + len % 2;
}

fn writeChunk(w: *Writer, kind: *const [4]u8, data: []const u8) Writer.Error!void {
    try w.writeAll(kind);
    try w.writeInt(u32, @intCast(data.len), .little);
    try w.writeAll(data);
    if (data.len % 2 == 1) try w.writeByte(0);
}

test {
    _ = @import("tests/webp_test.zig");
}
