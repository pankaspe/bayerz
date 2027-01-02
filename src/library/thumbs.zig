//! The Library's thumbnails kept on disk, in Bayerz's cache folder (`$XDG_CACHE_HOME/bayerz`,
//! else `~/.cache/bayerz`; deleting it loses nothing but time). One file a photo, named by the
//! photo's key (its size and first bytes: a moved file keeps its thumbnail, an unplugged disk's
//! stay), holding which edit it shows and whether it is Bayerz's own picture or the camera's.
//!
//! A file: magic "BZTH", version, kind, width and height (u16), the edit's key (u64), the
//! pixels (RGB, three bytes each, row after row), then a CRC-32 of everything before it. All
//! numbers little-endian. A file that is not exactly that is refused (and made again).

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const magic = "BZTH";
/// Raised as well when photos already seen come out with other colours or exposure.
pub const version: u8 = 4;
/// The longer side of a thumbnail made.
pub const side = 384;
/// The longer side of a thumbnail read (one a little larger is still a thumbnail).
pub const max_side = 1024;
pub const extension = ".bzt";

const header_bytes = 4 + 1 + 1 + 2 + 2 + 8;

/// Bytes of the largest file read.
pub const max_bytes = header_bytes + max_side * max_side * 3 + 4;

pub const Kind = enum(u8) {
    /// Developed by Bayerz: the photo's edit, or its neutral start.
    render = 0,
    /// The camera's JPEG made small: stands in until Bayerz's own is made, or for good when
    /// Settings asks for the camera's previews.
    camera = 1,
};

pub const Thumb = struct {
    kind: Kind,
    width: u16,
    height: u16,
    /// What `editKey` gave for the edit it shows (`none`: unedited).
    edit: u64,
    /// RGB, `width` × `height` × 3 bytes.
    pixels: []const u8,
};

pub const Error = error{
    /// Not a thumbnail file, damaged, or of a size not read.
    InvalidThumb,
};

/// The edit key of a photo without a sidecar.
pub const none: u64 = 0;

/// The key of the edit a sidecar holds, given as the pieces of its bytes that say what the edit
/// is (the rating left out); `none` without one.
pub fn editKey(sidecar: ?[2][]const u8) u64 {
    const parts = sidecar orelse return none;
    var h: std.hash.Wyhash = .init(0x42544845);
    h.update(parts[0]);
    h.update(parts[1]);
    return h.final() | 1;
}

/// A photo's key: its size and the hash of its first bytes (`Index.headHash`).
pub fn key(size: u64, head: u64) u64 {
    var h: std.hash.Wyhash = .init(0x4254484b);
    h.update(std.mem.asBytes(&std.mem.nativeToLittle(u64, size)));
    h.update(std.mem.asBytes(&std.mem.nativeToLittle(u64, head)));
    return h.final();
}

/// The file of `k` below the cache's thumbnail folder: "ab/abcdef0123456789.bzt" (a folder
/// per first byte, so none holds too many).
pub fn name(buf: *[2 + 1 + 16 + extension.len]u8, k: u64) []const u8 {
    const hex = std.fmt.hex(std.mem.nativeToBig(u64, k));
    return std.fmt.bufPrint(buf, "{s}/{s}" ++ extension, .{ hex[0..2], &hex }) catch unreachable;
}

/// The size a picture of `width` × `height` is made at: its longer side `side`, never larger.
pub fn fit(width: u32, height: u32) [2]u32 {
    const long = @max(width, height, 1);
    if (long <= side) return .{ @max(width, 1), @max(height, 1) };
    const f = @as(f64, side) / @as(f64, @floatFromInt(long));
    return .{
        @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(width)) * f)))),
        @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(height)) * f)))),
    };
}

/// The thumbnail in `bytes` (its pixels point into them).
pub fn parse(bytes: []const u8) Error!Thumb {
    if (bytes.len < header_bytes + 3 + 4 or bytes.len > max_bytes) return error.InvalidThumb;
    if (!std.mem.eql(u8, bytes[0..4], magic) or bytes[4] != version) return error.InvalidThumb;
    const kind = std.enums.fromInt(Kind, bytes[5]) orelse return error.InvalidThumb;
    const width = std.mem.readInt(u16, bytes[6..8], .little);
    const height = std.mem.readInt(u16, bytes[8..10], .little);
    if (width == 0 or height == 0 or width > max_side or height > max_side) return error.InvalidThumb;
    const n = @as(usize, width) * height * 3;
    if (bytes.len != header_bytes + n + 4) return error.InvalidThumb;
    const body = bytes[0 .. bytes.len - 4];
    if (std.hash.Crc32.hash(body) != std.mem.readInt(u32, bytes[bytes.len - 4 ..][0..4], .little)) return error.InvalidThumb;
    return .{
        .kind = kind,
        .width = width,
        .height = height,
        .edit = std.mem.readInt(u64, bytes[10..18], .little),
        .pixels = bytes[header_bytes..][0..n],
    };
}

/// Writes `t` as a file's bytes.
pub fn write(t: Thumb, w: *std.Io.Writer) std.Io.Writer.Error!void {
    std.debug.assert(t.width > 0 and t.height > 0 and t.width <= max_side and t.height <= max_side);
    std.debug.assert(t.pixels.len == @as(usize, t.width) * t.height * 3);
    var head: [header_bytes]u8 = undefined;
    head[0..4].* = magic.*;
    head[4] = version;
    head[5] = @backingInt(t.kind);
    std.mem.writeInt(u16, head[6..8], t.width, .little);
    std.mem.writeInt(u16, head[8..10], t.height, .little);
    std.mem.writeInt(u64, head[10..18], t.edit, .little);
    var crc: std.hash.Crc32 = .init();
    crc.update(&head);
    crc.update(t.pixels);
    try w.writeAll(&head);
    try w.writeAll(t.pixels);
    try w.writeInt(u32, crc.final(), .little);
}

/// Bayerz's cache folder from the environment's `XDG_CACHE_HOME` and `HOME` (either may be
/// null): absolute, in `arena`; null when neither gives one.
pub fn cacheDir(arena: Allocator, xdg_cache_home: ?[]const u8, home: ?[]const u8) Allocator.Error!?[]const u8 {
    if (xdg_cache_home) |x| if (x.len > 0 and x[0] == '/') return try std.fs.path.join(arena, &.{ x, "bayerz" });
    if (home) |h| if (h.len > 0 and h[0] == '/') return try std.fs.path.join(arena, &.{ h, ".cache", "bayerz" });
    return null;
}

/// A thumbnail read from the cache: `pixels` owned.
pub const Owned = struct {
    thumb: Thumb,
    bytes: []u8,

    pub fn deinit(o: *Owned, gpa: Allocator) void {
        gpa.free(o.bytes);
        o.* = undefined;
    }
};

/// The thumbnail of `k` in the folder `dir` (absolute); null when there is none, or it cannot
/// be read or is damaged (it is made again).
pub fn load(gpa: Allocator, io: std.Io, dir: []const u8, k: u64) Allocator.Error!?Owned {
    var buf: [2 + 1 + 16 + extension.len]u8 = undefined;
    const path = try std.fs.path.join(gpa, &.{ dir, name(&buf, k) });
    defer gpa.free(path);
    const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(max_bytes + 1)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return null,
    };
    const t = parse(bytes) catch {
        gpa.free(bytes);
        return null;
    };
    return .{ .thumb = t, .bytes = bytes };
}

/// Writes `t` as the thumbnail of `k` in the folder `dir` (absolute, made when missing), in
/// one step (a new file renamed over the old).
pub fn save(gpa: Allocator, io: std.Io, dir: []const u8, k: u64, t: Thumb) !void {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    write(t, &out.writer) catch return error.OutOfMemory;
    var buf: [2 + 1 + 16 + extension.len]u8 = undefined;
    const rel = name(&buf, k);
    const sub = try std.fs.path.join(gpa, &.{ dir, std.fs.path.dirname(rel).? });
    defer gpa.free(sub);
    var folder = try std.Io.Dir.cwd().createDirPathOpen(io, sub, .{});
    defer folder.close(io);
    var atomic = try folder.createFileAtomic(io, std.fs.path.basename(rel), .{ .replace = true });
    defer atomic.deinit(io);
    var fw = atomic.file.writer(io, &.{});
    fw.interface.writeAll(out.written()) catch return fw.err orelse error.WriteFailed;
    try atomic.replace(io);
}

test {
    _ = @import("tests/thumbs_test.zig");
}
