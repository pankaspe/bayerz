//! A developed picture encoded into a file: replaced only once complete, so a failure leaves
//! no half-written picture behind.

const std = @import("std");
const core = @import("bz_core");
const codec = @import("bz_codec");

/// The formats a picture is written in.
pub const Format = enum {
    png,
    tiff,
    jpeg,
    webp,

    /// The extension a file of it is given.
    pub fn extension(f: Format) []const u8 {
        return switch (f) {
            .png => ".png",
            .tiff => ".tif",
            .jpeg => ".jpg",
            .webp => ".webp",
        };
    }

    /// Whether it can hold a press's inks.
    pub fn holdsCmyk(f: Format) bool {
        return switch (f) {
            .tiff, .jpeg => true,
            .png, .webp => false,
        };
    }

    /// Whether it can hold 16 bits a sample.
    pub fn holds16(f: Format) bool {
        return switch (f) {
            .png, .tiff => true,
            .jpeg, .webp => false,
        };
    }

    /// The longest side it can hold.
    pub fn maxSide(f: Format) u32 {
        return if (f == .webp) codec.webp.max_side else core.limits.max_dimension;
    }

    /// Its name, as people write it.
    pub fn word(f: Format) []const u8 {
        return switch (f) {
            .png => "PNG",
            .tiff => "TIFF",
            .jpeg => "JPEG",
            .webp => "WebP",
        };
    }

    /// The format a file's extension names, case ignored.
    pub fn ofExtension(path: []const u8) ?Format {
        const ext = std.fs.path.extension(path);
        inline for (.{ .{ ".png", Format.png }, .{ ".tif", Format.tiff }, .{ ".tiff", Format.tiff }, .{ ".jpg", Format.jpeg }, .{ ".jpeg", Format.jpeg }, .{ ".webp", Format.webp } }) |e| {
            if (std.ascii.eqlIgnoreCase(ext, e[0])) return e[1];
        }
        return null;
    }
};

/// What a picture is written with besides its samples.
pub const Encoding = struct {
    format: Format,
    /// 1 to 100. Null: WebP lossless, JPEG at 90; the others have none.
    quality: ?u8 = null,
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
    const size = try fill(gpa, io, &atomic, raster, e, why);
    atomic.replace(io) catch |err| {
        why.* = .{ .step = .replace, .err = err };
        return error.Failed;
    };
    return size;
}

/// A file written beside the others: its bytes and where it went (owned).
pub const Written = struct { bytes: u64, path: []u8 };

/// The most names `fileBeside` tries.
pub const max_names = 100_000;

/// As `file`, but never over anything already there (a file, a folder, a link, dangling
/// too): when `out` is taken, the first free of `out` with `_2`, `_3`… before its
/// extension. Each name is claimed atomically, once the picture is complete.
pub fn fileBeside(gpa: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, out: []const u8, raster: codec.Raster, e: Encoding, why: *Failure) error{ OutOfMemory, Failed }!Written {
    var path = try gpa.dupe(u8, out);
    errdefer gpa.free(path);
    var atomic = dir.createFileAtomic(io, out, .{}) catch |err| {
        why.* = .{ .step = .create, .err = err };
        return error.Failed;
    };
    defer atomic.deinit(io);
    const size = try fill(gpa, io, &atomic, raster, e, why);
    const ext = std.fs.path.extension(out);
    const stem = out[0 .. out.len - ext.len];
    // The atomic file names its place from `out`'s folder or from `dir`: the tail of `out`.
    const tail = atomic.dest_sub_path.len;
    std.debug.assert(std.mem.endsWith(u8, out, atomic.dest_sub_path));
    var n: u32 = 1;
    while (true) {
        atomic.dest_sub_path = path[out.len - tail ..];
        atomic.link(io) catch |err| switch (err) {
            error.PathAlreadyExists => {
                n += 1;
                if (n > max_names) {
                    why.* = .{ .step = .replace, .err = err };
                    return error.Failed;
                }
                gpa.free(path);
                path = try std.fmt.allocPrint(gpa, "{s}_{d}{s}", .{ stem, n, ext });
                continue;
            },
            else => {
                why.* = .{ .step = .replace, .err = err };
                return error.Failed;
            },
        };
        return .{ .bytes = size, .path = path };
    }
}

/// `raster` encoded into `atomic`'s file, flushed: the bytes written.
fn fill(gpa: std.mem.Allocator, io: std.Io, atomic: *std.Io.File.Atomic, raster: codec.Raster, e: Encoding, why: *Failure) error{ OutOfMemory, Failed }!u64 {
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
    return fw.pos;
}

/// `raster` encoded as `e` says into `w`.
pub fn encode(gpa: std.mem.Allocator, io: std.Io, w: *std.Io.Writer, raster: codec.Raster, e: Encoding) !void {
    return switch (e.format) {
        .png => codec.png.encode(gpa, io, w, raster, .{ .color = e.color, .metadata = e.metadata }),
        .tiff => codec.tiff.encode(gpa, io, w, raster, .{ .color = e.color, .metadata = e.metadata }),
        .jpeg => codec.jpeg.encode(gpa, io, w, raster, .{ .quality = e.quality orelse 90, .color = e.color, .metadata = e.metadata }),
        .webp => codec.webp.encode(gpa, io, w, raster, .{ .quality = e.quality, .color = e.color, .metadata = e.metadata }),
    };
}

test "Format: by extension, case ignored" {
    try std.testing.expectEqual(Format.tiff, Format.ofExtension("a/B.TIFF").?);
    try std.testing.expectEqual(Format.jpeg, Format.ofExtension("x.jpeg").?);
    try std.testing.expectEqual(Format.webp, Format.ofExtension("x.WebP").?);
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

test "fileBeside: never over a file, a link or a dangling link; the next free name" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const pixels = [_]u8{ 1, 2, 3 };
    const raster: codec.Raster = .{ .width = 1, .height = 1, .channels = .rgb, .samples = .{ .@"8" = &pixels } };
    var why: Failure = .{};
    try tmp.dir.writeFile(io, .{ .sub_path = "a.png", .data = "mine" });
    try tmp.dir.symLink(io, "nowhere", "a_2.png", .{});
    const first = try fileBeside(gpa, io, tmp.dir, "a.png", raster, .{ .format = .png }, &why);
    defer gpa.free(first.path);
    try std.testing.expectEqualStrings("a_3.png", first.path);
    const kept = try tmp.dir.readFileAlloc(io, "a.png", gpa, .unlimited);
    defer gpa.free(kept);
    try std.testing.expectEqualStrings("mine", kept);
    var link_buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("nowhere", link_buf[0..try tmp.dir.readLink(io, "a_2.png", &link_buf)]);
    const bytes = try tmp.dir.readFileAlloc(io, "a_3.png", gpa, .unlimited);
    defer gpa.free(bytes);
    try std.testing.expectEqual(bytes.len, first.bytes);
    try tmp.dir.createDirPath(io, "sub");
    const nested = try fileBeside(gpa, io, tmp.dir, "sub/c.png", raster, .{ .format = .png }, &why);
    defer gpa.free(nested.path);
    const again = try fileBeside(gpa, io, tmp.dir, "sub/c.png", raster, .{ .format = .png }, &why);
    defer gpa.free(again.path);
    try std.testing.expectEqualStrings("sub/c_2.png", again.path);
    try tmp.dir.access(io, "sub/c_2.png", .{});
    const fresh = try fileBeside(gpa, io, tmp.dir, "b.png", raster, .{ .format = .png }, &why);
    defer gpa.free(fresh.path);
    try std.testing.expectEqualStrings("b.png", fresh.path);
}
