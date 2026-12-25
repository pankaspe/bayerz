//! Which camera wrote a RAW file whose container is not a TIFF (Fujifilm's RAF, Canon's CR3,
//! Minolta's MRW, Sigma's X3F): what can be said of a file Bayerz does not read yet. The others
//! say it in their EXIF (`Metadata`).

const std = @import("std");
const ByteSource = @import("ByteSource.zig");
const Tiff = @import("Tiff.zig");
const Exif = @import("Exif.zig");

pub const Format = enum {
    raf,
    cr3,
    mrw,
    x3f,

    /// As its files end, in capitals.
    pub fn name(f: Format) []const u8 {
        return switch (f) {
            .raf => "RAF",
            .cr3 => "CR3",
            .mrw => "MRW",
            .x3f => "X3F",
        };
    }
};

/// Texts are views of the file.
pub const Identity = struct {
    format: Format,
    make: ?[]const u8 = null,
    model: ?[]const u8 = null,
};

/// Boxes (or blocks) looked at in one container, at most.
const max_boxes = 64;
/// The box of a CR3's `moov` that holds the camera's own ones.
const canon_uuid = "\x85\xc0\xb6\x87\x82\x0f\x11\xe0\x81\x11\xf4\xce\x46\x2b\x6a\x48";

/// What `src` is; null when it is none of these formats. A camera that cannot be read is left
/// out, never an error.
pub fn identify(src: ByteSource) ?Identity {
    if (src.startsWith("FUJIFILMCCD-RAW ")) {
        const field = src.slice(28, 32) catch return .{ .format = .raf };
        return .{ .format = .raf, .make = "FUJIFILM", .model = textOf(field) };
    }
    if (src.startsWith("FOVb")) return .{ .format = .x3f };
    if (src.startsWith("\x00MRM")) return minolta(src);
    const brand = src.slice(4, 8) catch return null;
    if (std.mem.eql(u8, brand, "ftypcrx ")) return canon(src);
    return null;
}

/// A fixed field's text up to its first NUL; null when there is none.
fn textOf(field: []const u8) ?[]const u8 {
    const end = std.mem.indexOfScalar(u8, field, 0) orelse field.len;
    const t = std.mem.trim(u8, field[0..end], " ");
    return if (t.len > 0) t else null;
}

/// The camera named by the TIFF in `src`.
fn fromTiff(format: Format, src: ByteSource) Identity {
    const t = Tiff.open(src, .{}, null) catch return .{ .format = format };
    const ifd0 = t.ifd(t.first_ifd, null) catch return .{ .format = format };
    const e: Exif = .read(t, ifd0);
    return .{ .format = format, .make = e.make, .model = e.model };
}

fn canon(src: ByteSource) Identity {
    const none: Identity = .{ .format = .cr3 };
    const moov = box(src, "moov") orelse return none;
    const own = box(moov, "uuid" ++ canon_uuid) orelse return none;
    return fromTiff(.cr3, box(own, "CMT1") orelse return none);
}

/// What the first box in `src` starting with `kind` (its type, a `uuid`'s own id after it) holds.
fn box(src: ByteSource, kind: []const u8) ?ByteSource {
    var at: u64 = 0;
    for (0..max_boxes) |_| {
        var head: u64 = 8;
        var size: u64 = src.int(u32, at, .big) catch return null;
        // 1: a 64-bit size follows the type; 0: up to the end.
        if (size == 1) {
            size = src.int(u64, at + 8, .big) catch return null;
            head = 16;
        } else if (size == 0) size = src.len() - at;
        if (size < head or !src.contains(at, size)) return null;
        const name = src.slice(at + 4, 4) catch return null;
        if (std.mem.eql(u8, name, kind[0..4])) {
            const id = kind[4..];
            const inner = src.sub(at + head, size - head) catch return null;
            if (inner.startsWith(id)) return inner.sub(id.len, inner.len() - id.len) catch null;
        }
        at += size;
    }
    return null;
}

fn minolta(src: ByteSource) Identity {
    var at: u64 = 8;
    for (0..max_boxes) |_| {
        const name = src.slice(at, 4) catch break;
        const size = src.int(u32, at + 4, .big) catch break;
        if (std.mem.eql(u8, name, "\x00TTW")) return fromTiff(.mrw, src.sub(at + 8, size) catch break);
        at += 8 + @as(u64, size);
    }
    return .{ .format = .mrw };
}

/// `make` and `model` as one name, the maker said once ("Canon" + "Canon EOS R5"; "NIKON
/// CORPORATION" + "NIKON Z 6"). Writes nothing when neither is known.
pub fn writeCamera(w: *std.Io.Writer, make: ?[]const u8, model: ?[]const u8) std.Io.Writer.Error!void {
    const m = make orelse return w.writeAll(model orelse "");
    const n = model orelse return w.writeAll(m);
    const first = m[0 .. std.mem.indexOfScalar(u8, m, ' ') orelse m.len];
    if (first.len > 0 and std.ascii.startsWithIgnoreCase(n, first) and (n.len == first.len or n[first.len] == ' ')) return w.writeAll(n);
    try w.print("{s} {s}", .{ m, n });
}

test {
    _ = @import("tests/identify_test.zig");
}
