//! Fujifilm's RAF container: a header with the camera's name and where three parts are: the
//! camera's JPEG, that also has the EXIF; a list of records about the picture (sizes, colour filter
//! pattern, white balance); the sensor data, in newer files behind a TIFF directory of its own.

const std = @import("std");
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const ByteSource = @import("ByteSource.zig");
const Tiff = @import("Tiff.zig");
const previews = @import("previews.zig");
const Raf = @This();

/// The whole file: offsets here are in it.
file: ByteSource,
/// The EXIF of the camera's JPEG.
main: Tiff,
jpeg: Range,
/// The records; empty when they cannot be read.
list: ByteSource,
/// The sensor data with its directory, if it has one.
data: ByteSource,
/// What the directory says of the picture (`tag`).
frame: ?Tiff.Ifd,
/// The sensor data of a second frame; empty in most files.
second: ByteSource = .init(""),

pub const Range = struct { offset: u64, length: u64 };

/// Records looked at, at most.
const max_records = 255;
/// Bytes of a record read, at most.
const max_record = 256;

/// Whether the file says it is one.
pub fn isRaf(src: ByteSource) bool {
    return src.startsWith("FUJIFILMCCD-RAW ");
}

/// Finds the parts of the RAF in `src`. Only the EXIF must be there.
pub fn open(src: ByteSource, diag: ?*Diagnostic) Tiff.Error!Raf {
    const jpeg = part(src, 84) orelse return fail(diag, "raf without its jpeg");
    const exif = previews.exifOf(jpeg.src) orelse return fail(diag, "raf without exif");
    const data = if (part(src, 100)) |p| p.src else ByteSource.init("");
    return .{
        .file = src,
        .main = try Tiff.open(exif, .{}, diag),
        .jpeg = .{ .offset = jpeg.offset, .length = jpeg.src.len() },
        .list = if (part(src, 92)) |p| p.src else .init(""),
        .data = data,
        .frame = directory(data),
        .second = if (part(src, 128)) |p| p.src else .init(""),
    };
}

const Part = struct { offset: u64, src: ByteSource };

/// The part whose offset and length are at `at` in the header. One that says to be longer than the
/// file is what there is of it.
fn part(src: ByteSource, at: u64) ?Part {
    const offset = src.int(u32, at, .big) catch return null;
    const length = src.int(u32, at + 4, .big) catch return null;
    if (offset < 108 or offset >= src.len() or length == 0) return null;
    return .{ .offset = offset, .src = src.sub(offset, @min(length, src.len() - offset)) catch return null };
}

fn directory(data: ByteSource) ?Tiff.Ifd {
    const t = Tiff.open(data, .{}, null) catch return null;
    const first = t.ifd(t.first_ifd, null) catch return null;
    return t.ifd(first.int(tag.directory) orelse return null, null) catch null;
}

/// Whether the sensor took two frames at once: a second part as long as the first.
pub fn hasSecondFrame(r: Raf) bool {
    return r.data.len() != 0 and r.second.len() == r.data.len();
}

/// The offset in the file of `inner`, a part of it.
pub fn offsetOf(r: Raf, inner: ByteSource) u64 {
    return @intFromPtr(inner.bytes.ptr) - @intFromPtr(r.file.bytes.ptr);
}

/// The bytes of the record `id`, when it has `least` of them or more.
pub fn record(r: Raf, which: u16, least: u64) ?[]const u8 {
    const count = r.list.int(u32, 0, .big) catch return null;
    var at: u64 = 4;
    for (0..@min(count, max_records)) |_| {
        const kind = r.list.int(u16, at, .big) catch return null;
        const size = r.list.int(u16, at + 2, .big) catch return null;
        if (kind == which) return if (size < least) null else r.list.slice(at + 4, @min(size, max_record)) catch null;
        at += 4 + @as(u64, size);
    }
    return null;
}

/// The first `n` 16-bit words of the record `id`.
pub fn words(r: Raf, which: u16, comptime n: usize) ?[n]u16 {
    const b = r.record(which, 2 * n) orelse return null;
    var out: [n]u16 = undefined;
    for (&out, 0..) |*o, k| o.* = std.mem.readInt(u16, b[2 * k ..][0..2], .big);
    return out;
}

/// The records.
pub const id = struct {
    /// Height and width, borders included.
    pub const full_size: u16 = 0x100;
    /// Top and left, then height and width, of the picture.
    pub const crop_origin: u16 = 0x110;
    pub const crop_size: u16 = 0x111;
    pub const layout: u16 = 0x130;
    /// 36 colours, from the last to the first.
    pub const xtrans: u16 = 0x131;
    pub const white_balance: u16 = 0x2FF0;
    pub const black: u16 = 0x4000;
    pub const exposure_bias: u16 = 0x9650;
};

/// The tags of the sensor data's directory.
pub const tag = struct {
    pub const directory: u16 = 0xF000;
    pub const width: u16 = 0xF001;
    pub const height: u16 = 0xF002;
    pub const bits: u16 = 0xF003;
    /// Not 0: packed in 32-bit words, the first sample in the high bits.
    pub const high_first: u16 = 0xF006;
    pub const offset: u16 = 0xF007;
    pub const length: u16 = 0xF008;
    /// One per place of the colour filter pattern.
    pub const black: u16 = 0xF00A;
    pub const distortion: u16 = 0xF00B;
    /// Green, red, blue, and the light they are for, twice.
    pub const white_standard: u16 = 0xF00C;
    pub const white_auto: u16 = 0xF00D;
    pub const white_balance: u16 = 0xF00E;
    pub const chromatic_aberration: u16 = 0xF00F;
    pub const vignetting: u16 = 0xF010;
};

fn fail(diag: ?*Diagnostic, reason: []const u8) error{InvalidIfd} {
    Diagnostic.set(diag, .{ .reason = reason });
    return error.InvalidIfd;
}

comptime {
    Tiff.expectUniqueTags(id);
    Tiff.expectUniqueTags(tag);
}

test {
    _ = @import("tests/raf_test.zig");
}
