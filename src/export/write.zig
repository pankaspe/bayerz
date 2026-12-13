//! A developed picture encoded into a file: replaced only once complete, so a failure leaves
//! no half-written picture behind.

const std = @import("std");
const codec = @import("bz_codec");

/// The formats a picture is written in.
pub const Format = enum {
    png,
    tiff,
    jpeg,

    /// The extension a file of it is given.
    pub fn extension(f: Format) []const u8 {
        return switch (f) {
            .png => ".png",
            .tiff => ".tif",
            .jpeg => ".jpg",
        };
    }

    /// The format a file's extension names, case ignored.
    pub fn ofExtension(path: []const u8) ?Format {
        const ext = std.fs.path.extension(path);
        inline for (.{ .{ ".png", Format.png }, .{ ".tif", Format.tiff }, .{ ".tiff", Format.tiff }, .{ ".jpg", Format.jpeg }, .{ ".jpeg", Format.jpeg } }) |e| {
            if (std.ascii.eqlIgnoreCase(ext, e[0])) return e[1];
        }
        return null;
    }
};

/// What a picture is written with besides its samples.
pub const Encoding = struct {
    format: Format,
    /// JPEG's, 1 to 100.
    quality: u8 = 90,
    color: codec.Color = .srgb,
    metadata: ?*const codec.exif.Fields = null,
};

/// The step a write failed at, and the error it met.
pub const Failure = struct {
    step: Step = .create,
    err: anyerror = error.Unexpected,

    pub const Step = enum { create, encode, write, replace };
};

/// `raster` encoded as `e` says into `out` (from `dir`), replaced only once complete: the bytes
/// written. `error.Failed`: `why` says where and why.
pub fn file(gpa: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, out: []const u8, raster: codec.Raster, e: Encoding, why: *Failure) error{ OutOfMemory, Failed }!u64 {
    var atomic = dir.createFileAtomic(io, out, .{ .replace = true }) catch |err| {
        why.* = .{ .step = .create, .err = err };
        return error.Failed;
    };
    defer atomic.deinit(io);
    var buf: [64 * 1024]u8 = undefined;
    var fw = atomic.file.writer(io, &buf);
    const w = &fw.interface;
    encode(gpa, io, w, raster, e) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.WriteFailed => {
            why.* = .{ .step = .write, .err = fw.err orelse error.WriteFailed };
            return error.Failed;
        },
        else => {
            why.* = .{ .step = .encode, .err = err };
            return error.Failed;
        },
    };
    w.flush() catch {
        why.* = .{ .step = .write, .err = fw.err orelse error.WriteFailed };
        return error.Failed;
    };
    const size = fw.pos;
    atomic.replace(io) catch |err| {
        why.* = .{ .step = .replace, .err = err };
        return error.Failed;
    };
    return size;
}

/// `raster` encoded as `e` says into `w`.
pub fn encode(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, raster: codec.Raster, e: Encoding) !void {
    return switch (e.format) {
        .png => codec.png.encode(gpa, io, w, raster, .{ .color = e.color, .metadata = e.metadata }),
        .tiff => codec.tiff.encode(gpa, io, w, raster, .{ .color = e.color, .metadata = e.metadata }),
        .jpeg => codec.jpeg.encode(gpa, io, w, raster, .{ .quality = e.quality, .color = e.color, .metadata = e.metadata }),
    };
}

test "Format: by extension, case ignored" {
    try std.testing.expectEqual(Format.tiff, Format.ofExtension("a/B.TIFF").?);
    try std.testing.expectEqual(Format.jpeg, Format.ofExtension("x.jpeg").?);
    try std.testing.expectEqual(null, Format.ofExtension("x.bmp"));
    try std.testing.expectEqualStrings(".tif", Format.tiff.extension());
}

test "file: written whole, or nothing left" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const pixels = [_]u8{ 255, 0, 0, 0, 255, 0, 0, 0, 255, 9, 9, 9 };
    const raster: codec.Raster = .{ .width = 2, .height = 2, .channels = .rgb, .samples = .{ .@"8" = &pixels } };
    var why: Failure = .{};
    const n = try file(gpa, io, tmp.dir, "a.png", raster, .{ .format = .png }, &why);
    const bytes = try tmp.dir.readFileAlloc(io, "a.png", gpa, .unlimited);
    defer gpa.free(bytes);
    try std.testing.expectEqual(bytes.len, n);
    try std.testing.expectEqualStrings("\x89PNG", bytes[0..4]);
    // A folder that does not exist: refused at creation.
    try std.testing.expectError(error.Failed, file(gpa, io, tmp.dir, "no/such/a.png", raster, .{ .format = .png }, &why));
    try std.testing.expectEqual(Failure.Step.create, why.step);
}
