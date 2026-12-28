//! The JPEG images a RAW file carries besides its sensor data: thumbnails and previews, as the
//! camera rendered them. Found in any IFD (a JPEGInterchangeFormat pair, or a single JPEG
//! strip), in an RW2's JpgFromRaw field, in the Olympus maker note, in a CR3's own boxes and in a RAF's header. Each
//! is checked to be a baseline or progressive JPEG (lossless JPEG is sensor data, as in CR2) and
//! measured from its frame header; only a few bytes of each are read.

const std = @import("std");
const ByteSource = @import("ByteSource.zig");
const Tiff = @import("Tiff.zig");
const Metadata = @import("Metadata.zig");

const T = Tiff.tag;
/// Panasonic's tag for the camera's full-size JPEG, in an RW2's IFD0.
pub const jpg_from_raw: u16 = 0x2E;

/// One embedded JPEG.
pub const Preview = struct {
    /// Where its bytes are in the file.
    offset: u64,
    length: u64,
    width: u16,
    height: u16,

    fn pixels(p: Preview) u32 {
        return @as(u32, p.width) * p.height;
    }
};

/// Most previews listed; a file with more keeps the largest.
pub const max_previews = 8;

/// The previews of a file, largest first.
pub const List = struct {
    items: [max_previews]Preview = undefined,
    len: u8 = 0,

    pub fn slice(l: *const List) []const Preview {
        return l.items[0..l.len];
    }

    /// The largest, or null when there is none.
    pub fn largest(l: List) ?Preview {
        return if (l.len == 0) null else l.items[0];
    }

    fn add(l: *List, p: Preview) void {
        for (l.slice()) |q| if (q.offset == p.offset) return;
        if (l.len == max_previews) {
            if (!larger(p, l.items[max_previews - 1])) return;
            l.len -= 1;
        }
        // Insertion keeps the list sorted.
        var k: usize = l.len;
        while (k > 0 and larger(p, l.items[k - 1])) : (k -= 1) l.items[k] = l.items[k - 1];
        l.items[k] = p;
        l.len += 1;
    }

    fn larger(a: Preview, b: Preview) bool {
        return a.pixels() > b.pixels() or (a.pixels() == b.pixels() and a.length > b.length);
    }
};

/// The previews of the file whose metadata is `m`.
pub fn find(m: Metadata) List {
    var finder: Finder = .{ .src = m.tiff.src };
    // The TIFF of a RAF or a CR3 is a part of the file: its offsets are not the file's.
    if (m.raf == null and m.cr3 == null) _ = m.tiff.walk(&finder, .{}, null);
    if (m.cr3) |c| {
        finder.src = c.file;
        for (c.jpegs) |j| if (j) |r| finder.consider(r.offset, r.length);
        return finder.list;
    }
    if (m.raf) |r| {
        finder.src = r.file;
        finder.consider(r.jpeg.offset, r.jpeg.length);
        // The thumbnail in the EXIF.
        var inner: Finder = .{ .src = m.tiff.src };
        _ = m.tiff.walk(&inner, .{}, null);
        for (inner.list.slice()) |p| finder.consider(r.offsetOf(m.tiff.src) + p.offset, p.length);
        return finder.list;
    }
    if (m.tiff.kind == .rw2) {
        if (m.ifd0.find(jpg_from_raw)) |e| if (!e.isInline()) {
            finder.consider(e.offset, e.byteLen() orelse 0);
        };
    }
    if (m.olympus_note) |note| {
        if (note.summary().preview) |p| finder.consider(p.offset, p.length);
    }
    return finder.list;
}

const Finder = struct {
    src: ByteSource,
    list: List = .{},

    pub fn visit(f: *Finder, ifd: Tiff.Ifd, _: Tiff.Place) void {
        if (ifd.int(T.jpeg_interchange_format)) |at| {
            if (ifd.int(T.jpeg_interchange_format_length)) |n| f.consider(at, n);
        }
        const compression = ifd.int(T.compression) orelse return;
        if (compression != 6 and compression != 7) return;
        const photometric = ifd.int(T.photometric) orelse 0;
        if (photometric == 32803 or photometric == 34892) return; // sensor data
        const offsets = ifd.ints(T.strip_offsets, 1) orelse return;
        const counts = ifd.ints(T.strip_byte_counts, 1) orelse return;
        f.consider(offsets.get(0), counts.get(0));
    }

    fn consider(f: *Finder, offset: u64, length: u64) void {
        const jpeg = f.src.sub(offset, length) catch return;
        const size = frameSize(jpeg) orelse return;
        f.list.add(.{ .offset = offset, .length = length, .width = size[0], .height = size[1] });
    }
};

/// Segments looked at before the frame header; real files have a handful.
const max_segments = 64;

/// Width and height of a baseline or progressive JPEG, from its frame header; null for
/// anything else (lossless, not a JPEG, broken).
pub fn frameSize(jpeg: ByteSource) ?[2]u16 {
    if (!jpeg.startsWith("\xff\xd8")) return null;
    var at: u64 = 2;
    for (0..max_segments) |_| {
        const head = jpeg.slice(at, 4) catch return null;
        if (head[0] != 0xff) return null;
        const marker = head[1];
        // Fill bytes before a marker.
        if (marker == 0xff) {
            at += 1;
            continue;
        }
        const length = std.mem.readInt(u16, head[2..4], .big);
        if (length < 2) return null;
        switch (marker) {
            // Baseline, extended, progressive (Huffman).
            0xc0, 0xc1, 0xc2 => {
                const sof = jpeg.slice(at + 4, 5) catch return null;
                const height = std.mem.readInt(u16, sof[1..3], .big);
                const width = std.mem.readInt(u16, sof[3..5], .big);
                if (width == 0 or height == 0) return null;
                return .{ width, height };
            },
            // Any other frame type, or image data before a frame.
            0xc3, 0xc5...0xc7, 0xc9...0xcb, 0xcd...0xcf, 0xda, 0xd9 => return null,
            else => at += 2 + @as(u64, length),
        }
    }
    return null;
}

/// The TIFF container of a JPEG's EXIF segment (APP1 "Exif\0\0"), when it has one before its
/// image data.
pub fn exifOf(jpeg: ByteSource) ?ByteSource {
    if (!jpeg.startsWith("\xff\xd8")) return null;
    var at: u64 = 2;
    for (0..max_segments) |_| {
        const head = jpeg.slice(at, 4) catch return null;
        if (head[0] != 0xff) return null;
        const marker = head[1];
        if (marker == 0xff) {
            at += 1;
            continue;
        }
        const length = std.mem.readInt(u16, head[2..4], .big);
        if (length < 2) return null;
        switch (marker) {
            0xe1 => if (length >= 8) {
                const id = jpeg.slice(at + 4, 6) catch return null;
                if (std.mem.eql(u8, id, "Exif\x00\x00")) return jpeg.sub(at + 10, length - 8) catch null;
            },
            // A frame, or image data: the metadata segments come before.
            0xc0...0xc3, 0xc5...0xc7, 0xc9...0xcb, 0xcd...0xcf, 0xda, 0xd9 => return null,
            else => {},
        }
        at += 2 + @as(u64, length);
    }
    return null;
}

test {
    _ = @import("tests/previews_test.zig");
}
