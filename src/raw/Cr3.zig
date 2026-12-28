//! Canon's CR3 container: boxes, as in an MP4. The EXIF is in four small TIFFs (`CMT1` to `CMT4`:
//! the main fields, the shooting data, the maker note, the place), the pictures in tracks (the
//! camera's JPEG, a small raw, the raw itself), and the colour table in one more maker note, kept
//! with the records of a last track.

const std = @import("std");
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const ByteSource = @import("ByteSource.zig");
const Tiff = @import("Tiff.zig");
const Exif = @import("Exif.zig");
const Cr3 = @This();

/// The whole file: offsets here are in it.
file: ByteSource,
/// The main fields (`CMT1`).
main: Tiff,
/// The TIFFs of the shooting data, the maker note and the place, as their only IFDs.
exif: ?Tiff.Ifd = null,
note: ?Tiff.Ifd = null,
gps: ?Tiff.Ifd = null,
/// The maker note that holds the colour table.
colors: ?Tiff.Ifd = null,
/// The one that holds the lens's corrections.
lens: ?Tiff.Ifd = null,
raw: ?Raw = null,
/// The camera's JPEGs: the full one, the middle one, the thumbnail.
jpegs: [3]?Range = @splat(null),

pub const Range = struct { offset: u64, length: u64 };

/// The track of the sensor data.
pub const Raw = struct {
    data: Range,
    /// How it is compressed (`CMP1`).
    layout: []const u8,
    /// The sensor's areas (`IAD1`), 16-bit words.
    areas: ?[]const u8,
    /// Photosites.
    size: u64,
};

/// Boxes looked at in one container, at most.
const max_boxes = 64;
/// Records looked at in the last track, at most.
const max_records = 64;
/// The box of `moov` with Canon's own ones, and the one with the middle JPEG.
const own_uuid = "uuid\x85\xc0\xb6\x87\x82\x0f\x11\xe0\x81\x11\xf4\xce\x46\x2b\x6a\x48";
const preview_uuid = "uuid\xea\xf4\x2b\x5e\x1c\x98\x4b\x88\xb9\xfb\xb7\xdc\x40\x6e\x4d\x16";

/// Whether the file says it is one.
pub fn isCr3(src: ByteSource) bool {
    const brand = src.slice(4, 8) catch return false;
    return std.mem.eql(u8, brand, "ftypcrx ");
}

/// Finds the parts of the CR3 in `src`. Only the main fields must be there: any other part that
/// cannot be read is left out.
pub fn open(src: ByteSource, diag: ?*Diagnostic) Tiff.Error!Cr3 {
    const moov = box(src, 0, "moov") orelse return fail(diag, "cr3 without a moov box");
    const own = box(moov, 0, own_uuid) orelse return fail(diag, "cr3 without canon's boxes");
    var c: Cr3 = .{
        .file = src,
        .main = try Tiff.open(box(own, 0, "CMT1") orelse return fail(diag, "cr3 without exif"), .{}, diag),
    };
    c.exif = only(box(own, 0, "CMT2"));
    c.note = only(box(own, 0, "CMT3"));
    c.gps = only(box(own, 0, "CMT4"));
    if (box(own, 0, "THMB")) |b| c.jpegs[2] = c.jpegIn(b, 8);
    if (box(src, 0, preview_uuid)) |b| if (box(b, 8, "PRVW")) |p| {
        c.jpegs[1] = c.jpegIn(p, 12);
    };
    var it: Boxes = .{ .src = moov };
    while (it.next()) |b| if (std.mem.eql(u8, b.kind, "trak")) c.track(b.inner);
    return c;
}

/// The offset in the file of `inner`, a part of it.
pub fn offsetOf(c: Cr3, inner: ByteSource) u64 {
    return @intFromPtr(inner.bytes.ptr) - @intFromPtr(c.file.bytes.ptr);
}

/// The JPEG in `b`, 16 bytes in, its size at `at`. HDR files have HEVC pictures there instead,
/// that nobody takes for one.
fn jpegIn(c: Cr3, b: ByteSource, at: u64) ?Range {
    const n = b.int(u32, at, .big) catch return null;
    if (!b.contains(16, n)) return null;
    return .{ .offset = c.offsetOf(b) + 16, .length = n };
}

fn only(b: ?ByteSource) ?Tiff.Ifd {
    const t = Tiff.open(b orelse return null, .{}, null) catch return null;
    return t.ifd(t.first_ifd, null) catch null;
}

fn track(c: *Cr3, trak: ByteSource) void {
    const media = box(trak, 0, "mdia") orelse return;
    const info = box(media, 0, "minf") orelse return;
    const table = box(info, 0, "stbl") orelse return;
    const kinds = box(table, 0, "stsd") orelse return;
    const sizes = box(table, 0, "stsz") orelse return;
    const places = box(table, 0, "co64") orelse return;
    // One size for all the samples, or one each: only the first sample counts.
    const same = sizes.int(u32, 4, .big) catch return;
    const at: Range = .{
        .length = if (same != 0) same else sizes.int(u32, 12, .big) catch return,
        .offset = places.int(u64, 8, .big) catch return,
    };
    if (!c.file.contains(at.offset, at.length)) return;
    if (box(kinds, 8, "CTMD") != null) return c.records(at);
    const picture = box(kinds, 8, "CRAW") orelse return;
    if (box(picture, 82, "JPEG") != null) {
        c.jpegs[0] = at;
        return;
    }
    const b = box(picture, 82, "CMP1") orelse return;
    const layout = b.slice(0, b.len()) catch return;
    if (layout.len < 32) return;
    const size = @as(u64, std.mem.readInt(u32, layout[8..12], .big)) * std.mem.readInt(u32, layout[12..16], .big);
    // The largest, and the first of two as large: the other is the difference between the halves of
    // a dual pixel sensor.
    if (c.raw) |r| if (size <= r.size) return;
    const areas = if (box(picture, 82, "CDI1")) |i| box(i, 4, "IAD1") else null;
    c.raw = .{
        .data = at,
        .layout = layout,
        .areas = if (areas) |a| a.slice(0, a.len()) catch null else null,
        .size = size,
    };
}

/// Looks for the colour table and the lens's corrections in the records at `at`: size, kind, then for some kinds TIFFs, each
/// after its size and the tag it stands for.
fn records(c: *Cr3, at: Range) void {
    const src = c.file.sub(at.offset, at.length) catch return;
    var pos: u64 = 0;
    for (0..max_records) |_| {
        const size = src.int(u32, pos, .little) catch return;
        const kind = src.int(u16, pos + 4, .little) catch return;
        if (size < 12 or !src.contains(pos, size)) return;
        if (kind >= 7 and kind <= 9) {
            var inner = src.sub(pos + 12, size - 12) catch return;
            for (0..max_records) |_| {
                const n = inner.int(u32, 0, .little) catch break;
                const stands = inner.int(u32, 4, .little) catch break;
                if (n < 8 or !inner.contains(0, n)) break;
                if (stands == Exif.tag.maker_note) if (only(inner.sub(8, n - 8) catch null)) |ifd| {
                    if (c.colors == null and ifd.find(0x4001) != null) c.colors = ifd;
                    if (c.lens == null and ifd.find(0x4015) != null) c.lens = ifd;
                    if (c.colors != null and c.lens != null) return;
                };
                inner = inner.sub(n, inner.len() - n) catch break;
            }
        }
        pos += size;
    }
}

const Boxes = struct {
    src: ByteSource,
    pos: u64 = 0,
    left: u32 = max_boxes,

    fn next(it: *Boxes) ?struct { kind: []const u8, inner: ByteSource } {
        if (it.left == 0) return null;
        it.left -= 1;
        const src = it.src;
        const at = it.pos;
        var head: u64 = 8;
        var size: u64 = src.int(u32, at, .big) catch return null;
        // 1: a 64-bit size follows the type; 0: up to the end.
        if (size == 1) {
            size = src.int(u64, at + 8, .big) catch return null;
            head = 16;
        } else if (size == 0) size = src.len() - at;
        if (size < head or !src.contains(at, size)) return null;
        it.pos = at + size;
        return .{
            .kind = src.slice(at + 4, 4) catch return null,
            .inner = src.sub(at + head, size - head) catch return null,
        };
    }
};

/// What the first box of `src` (from `start`) that begins with `kind` holds: its type, and for a
/// `uuid` its own id.
fn box(src: ByteSource, start: u64, kind: []const u8) ?ByteSource {
    var it: Boxes = .{ .src = src, .pos = start };
    while (it.next()) |b| {
        const id = kind[4..];
        if (std.mem.eql(u8, b.kind, kind[0..4]) and b.inner.startsWith(id)) return b.inner.sub(id.len, b.inner.len() - id.len) catch null;
    }
    return null;
}

fn fail(diag: ?*Diagnostic, reason: []const u8) error{InvalidIfd} {
    Diagnostic.set(diag, .{ .reason = reason });
    return error.InvalidIfd;
}

test {
    _ = @import("tests/cr3_test.zig");
}
