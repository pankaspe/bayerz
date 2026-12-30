//! The TIFF container: classic TIFF and BigTIFF, both byte orders, and (when asked) the raw
//! formats built like TIFF with their own magic (ORF, RW2).
//!
//! No copy, no allocation: IFDs and values are views of the source. Every offset, count and
//! size is checked before use (limits in `core.limits`). Typed reads return `null` on any
//! mismatch, never half a value.

const std = @import("std");
const Endian = std.builtin.Endian;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const ByteSource = @import("ByteSource.zig");
const Tiff = @This();

/// The bytes; offsets in the container are relative to its start.
src: ByteSource,
/// Byte order of every number in the container.
endian: Endian,
/// BigTIFF layout: 8-byte offsets and counts, 20-byte entries.
big: bool,
/// What the header said.
kind: Kind,
/// Offset of the first IFD; 0 when there is none.
first_ifd: u64,

/// The header a container was opened from.
pub const Kind = enum {
    /// Classic TIFF, magic 42.
    tiff,
    /// BigTIFF, magic 43.
    big_tiff,
    /// Olympus ORF: "IIRO", "IIRS" or "MMOR", classic layout.
    orf,
    /// Panasonic RW2 (and Leica RWL, Panasonic RAW): "IIU\x00", classic layout.
    rw2,
    /// No header: byte order and first IFD given by the caller (maker notes).
    headless,
};

/// What `open` accepts besides TIFF and BigTIFF.
pub const Options = struct {
    /// Also accept the raw magics (ORF, RW2).
    raw_magics: bool = false,
};

/// Why a container or an IFD could not be read.
pub const Error = error{ NotTiff, InvalidIfd };

/// A container from the header at the start of `src`. IFDs are checked when read.
pub fn open(src: ByteSource, options: Options, diag: ?*Diagnostic) Error!Tiff {
    const head = src.slice(0, 8) catch {
        Diagnostic.set(diag, .{ .reason = "shorter than a tiff header", .value = src.len(), .expected = 8 });
        return error.NotTiff;
    };
    const endian: Endian = if (std.mem.eql(u8, head[0..2], "II"))
        .little
    else if (std.mem.eql(u8, head[0..2], "MM"))
        .big
    else {
        Diagnostic.set(diag, .{ .reason = "no tiff byte order mark", .offset = 0 });
        return error.NotTiff;
    };
    const magic = std.mem.readInt(u16, head[2..4], endian);
    const classic: Tiff = .{
        .src = src,
        .endian = endian,
        .big = false,
        .kind = .tiff,
        .first_ifd = std.mem.readInt(u32, head[4..8], endian),
    };
    switch (magic) {
        42 => return classic,
        43 => {
            // BigTIFF: the header states the offset size (8), a reserved 0, then the offset.
            const offset_size = std.mem.readInt(u16, head[4..6], endian);
            if (offset_size != 8) {
                Diagnostic.set(diag, .{ .reason = "bigtiff offset size is not 8", .offset = 4, .value = offset_size, .expected = 8 });
                return error.NotTiff;
            }
            const reserved = std.mem.readInt(u16, head[6..8], endian);
            if (reserved != 0) {
                Diagnostic.set(diag, .{ .reason = "bigtiff reserved field is not 0", .offset = 6, .value = reserved, .expected = 0 });
                return error.NotTiff;
            }
            const first = src.int(u64, 8, endian) catch {
                Diagnostic.set(diag, .{ .reason = "shorter than a bigtiff header", .value = src.len(), .expected = 16 });
                return error.NotTiff;
            };
            return .{ .src = src, .endian = endian, .big = true, .kind = .big_tiff, .first_ifd = first };
        },
        else => {},
    }
    const raw_kind: ?Kind = for (raw_magics) |m| {
        if (std.mem.eql(u8, head[0..4], m.bytes)) break m.kind;
    } else null;
    const kind = raw_kind orelse {
        Diagnostic.set(diag, .{ .reason = "unknown tiff magic", .offset = 2, .value = magic, .expected = 42 });
        return error.NotTiff;
    };
    if (!options.raw_magics) {
        Diagnostic.set(diag, .{ .reason = "camera raw magic not accepted here", .offset = 2, .value = magic });
        return error.NotTiff;
    }
    var t = classic;
    t.kind = kind;
    return t;
}

/// The camera formats laid out like classic TIFF with another magic, as the first four bytes.
const raw_magics = [_]struct { bytes: []const u8, kind: Kind }{
    .{ .bytes = "IIRO", .kind = .orf },
    .{ .bytes = "IIRS", .kind = .orf },
    .{ .bytes = "MMOR", .kind = .orf },
    .{ .bytes = "IIU\x00", .kind = .rw2 },
};

/// A container without a header (maker notes): classic layout, offsets relative to `src`.
pub fn headless(src: ByteSource, endian: Endian, first_ifd: u64) Tiff {
    return .{ .src = src, .endian = endian, .big = false, .kind = .headless, .first_ifd = first_ifd };
}

/// Bytes of an IFD's entry count.
fn countSize(t: Tiff) u8 {
    return if (t.big) 8 else 2;
}

/// Bytes of one entry.
fn entrySize(t: Tiff) u8 {
    return if (t.big) 20 else 12;
}

/// Bytes of an offset, and of an entry's value field.
fn offsetSize(t: Tiff) u8 {
    return if (t.big) 8 else 4;
}

/// The IFD at `offset`: 1 to `limits.max_ifd_entries` entries, all in the source. A source
/// that ends right after the entries (small EXIF blocks) gives `next == 0`, `next_cut` set.
pub fn ifd(t: Tiff, offset: u64, diag: ?*Diagnostic) Error!Ifd {
    const count_bytes = t.src.slice(offset, t.countSize()) catch {
        Diagnostic.set(diag, .{ .reason = "ifd outside the data", .offset = offset, .value = t.src.len() });
        return error.InvalidIfd;
    };
    const count: u64 = if (t.big)
        std.mem.readInt(u64, count_bytes[0..8], t.endian)
    else
        std.mem.readInt(u16, count_bytes[0..2], t.endian);
    if (count == 0) {
        Diagnostic.set(diag, .{ .reason = "ifd has no entries", .offset = offset });
        return error.InvalidIfd;
    }
    if (count > limits.max_ifd_entries) {
        Diagnostic.set(diag, .{ .reason = "ifd entry count over limit", .offset = offset, .value = count, .expected = limits.max_ifd_entries });
        return error.InvalidIfd;
    }
    // No overflow: offset + countSize is within the source, count * entrySize is small.
    const table_at = offset + t.countSize();
    const table = t.src.slice(table_at, count * t.entrySize()) catch {
        Diagnostic.set(diag, .{ .reason = "ifd entries outside the data", .offset = offset, .value = count });
        return error.InvalidIfd;
    };
    const next_at = table_at + table.len;
    const next_bytes = t.src.slice(next_at, t.offsetSize()) catch null;
    return .{
        .tiff = t,
        .offset = offset,
        .table = table,
        .next = if (next_bytes) |b| readUnsigned(b, t.endian) else 0,
        .next_cut = next_bytes == null,
    };
}

/// The main chain of IFDs from `first_ifd`, following `next` links, as far as it is sound.
pub const Chain = struct {
    /// The IFDs read, in order: a prefix of the caller's buffer.
    ifds: []Ifd,
    /// Why the chain stopped.
    stop: Stop,

    /// How a chain ends.
    pub const Stop = enum {
        /// A `next` of 0: the normal end.
        end,
        /// The buffer, or `limits.max_ifd_chain`, is full and the chain goes on.
        limit,
        /// A `next` points to an IFD already in the chain.
        loop,
        /// A `next` points to something that is not a valid IFD.
        invalid,
    };
};

/// Reads the main chain into `buf` (at most `limits.max_ifd_chain` IFDs). Never fails: returns
/// the IFDs read so far, `stop` says why it ended, `diag` explains anything but `.end`.
pub fn chain(t: Tiff, buf: []Ifd, diag: ?*Diagnostic) Chain {
    const max = @min(buf.len, limits.max_ifd_chain);
    var n: usize = 0;
    var at = t.first_ifd;
    while (at != 0) : (n += 1) {
        if (n == max) {
            Diagnostic.set(diag, .{ .reason = "ifd chain over limit", .offset = at, .expected = max });
            return .{ .ifds = buf[0..n], .stop = .limit };
        }
        for (buf[0..n]) |seen| if (seen.offset == at) {
            Diagnostic.set(diag, .{ .reason = "ifd chain loops", .offset = at });
            return .{ .ifds = buf[0..n], .stop = .loop };
        };
        buf[n] = t.ifd(at, diag) catch return .{ .ifds = buf[0..n], .stop = .invalid };
        at = buf[n].next;
    }
    return .{ .ifds = buf[0..n], .stop = .end };
}

/// The standard tags whose values are offsets of further IFDs.
pub const child_tags = [_]u16{ tag.sub_ifds, tag.exif_ifd, tag.gps_ifd, tag.interop_ifd };

/// Where `walk` found an IFD.
pub const Place = struct {
    /// 0 for the main chain, +1 per pointer followed.
    depth: u8,
    /// The pointer tag that led here; 0 for the main chain.
    via: u16,
    /// Which of that tag's offsets (SubIFDs can be several).
    pointer: u8,
    /// Position in its chain (0 for the IFD the pointer names).
    index: u8,
};

/// What `walk` follows.
pub const WalkOptions = struct {
    /// Tags whose values are IFD offsets.
    child_tags: []const u16 = &child_tags,
    /// Whether to go on to the IFD each one says comes next: some tables on their own have other
    /// bytes in that place.
    follow_next: bool = true,
};

/// What `walk` found.
pub const WalkResult = struct {
    /// IFDs visited.
    visited: u16 = 0,
    /// IFD offsets reached a second time (loops, or one IFD linked from two places). Counted
    /// per pointer followed, so many more than IFDs: saturating, like `invalid` and `cut`.
    revisits: u32 = 0,
    /// Offsets that were not valid IFDs, and child tags that were not readable offsets.
    invalid: u32 = 0,
    /// Chains or branches not followed because a limit was reached.
    cut: u32 = 0,

    /// Whether nothing unusual was found.
    pub fn clean(r: WalkResult) bool {
        return r.revisits == 0 and r.invalid == 0 and r.cut == 0;
    }

    fn anomalies(r: WalkResult) u32 {
        return r.revisits +| r.invalid +| r.cut;
    }
};

/// Visits every IFD once: the main chain, then depth-first what the child tags point to,
/// within the `core.limits` IFD limits. `visitor` has `fn visit(visitor, Ifd, Place) void`.
/// Never fails: anomalies are counted, the first one is described in `diag`.
pub fn walk(t: Tiff, visitor: anytype, options: WalkOptions, diag: ?*Diagnostic) WalkResult {
    var w: Walker(@TypeOf(visitor)) = .{ .tiff = t, .visitor = visitor, .options = options, .diag = diag };
    w.chainFrom(t.first_ifd, .{ .depth = 0, .via = 0, .pointer = 0, .index = 0 });
    return w.result;
}

fn Walker(comptime Visitor: type) type {
    return struct {
        const Self = @This();
        tiff: Tiff,
        visitor: Visitor,
        options: WalkOptions,
        diag: ?*Diagnostic,
        seen: [limits.max_ifd_tree]u64 = undefined,
        result: WalkResult = .{},

        fn note(w: *Self, d: Diagnostic) void {
            if (w.result.anomalies() == 0) Diagnostic.set(w.diag, d);
        }

        // Recursion is bounded by limits.max_ifd_depth.
        fn chainFrom(w: *Self, start: u64, first: Place) void {
            const depth = first.depth;
            var at = start;
            var n: u8 = 0;
            while (at != 0) : (n += 1) {
                if (n == limits.max_ifd_chain) {
                    w.note(.{ .reason = "ifd chain over limit", .offset = at, .expected = limits.max_ifd_chain });
                    w.result.cut +|= 1;
                    return;
                }
                if (w.result.visited == limits.max_ifd_tree) {
                    w.note(.{ .reason = "ifd tree over limit", .offset = at, .expected = limits.max_ifd_tree });
                    w.result.cut +|= 1;
                    return;
                }
                if (std.mem.indexOfScalar(u64, w.seen[0..w.result.visited], at) != null) {
                    w.note(.{ .reason = "ifd reached twice", .offset = at });
                    w.result.revisits +|= 1;
                    return;
                }
                var d: Diagnostic = .{ .reason = "" };
                const found = w.tiff.ifd(at, &d) catch {
                    w.note(d);
                    w.result.invalid +|= 1;
                    return;
                };
                w.seen[w.result.visited] = at;
                w.result.visited += 1;
                var place = first;
                place.index = n;
                w.visitor.visit(found, place);
                for (w.options.child_tags) |child| {
                    const entry = found.find(child) orelse continue;
                    if (depth + 1 > limits.max_ifd_depth) {
                        w.note(.{ .reason = "ifd tree too deep", .offset = at, .value = child, .expected = limits.max_ifd_depth });
                        w.result.cut +|= 1;
                        continue;
                    }
                    const offsets = found.pointers(entry, limits.max_ifd_chain) orelse {
                        w.note(.{ .reason = "ifd pointer tag unreadable", .offset = at, .value = child });
                        w.result.invalid +|= 1;
                        continue;
                    };
                    for (0..offsets.len()) |k| {
                        w.chainFrom(offsets.get(k), .{ .depth = depth + 1, .via = child, .pointer = @intCast(k), .index = 0 });
                    }
                }
                at = if (w.options.follow_next) found.next else 0;
            }
        }
    };
}

/// The field types of TIFF 6.0 and BigTIFF. Unknown values are kept, with size 0.
pub const Type = enum(u16) {
    byte = 1,
    ascii = 2,
    short = 3,
    long = 4,
    /// Two LONGs: numerator, denominator.
    rational = 5,
    sbyte = 6,
    /// UNDEFINED: bytes whose meaning depends on the tag.
    undef = 7,
    sshort = 8,
    slong = 9,
    /// Two SLONGs: numerator, denominator.
    srational = 10,
    float = 11,
    double = 12,
    /// A LONG that is an IFD offset.
    ifd = 13,
    long8 = 16,
    slong8 = 17,
    /// A LONG8 that is an IFD offset.
    ifd8 = 18,
    _,

    /// Bytes of one value; 0 for an unknown type.
    pub fn size(t: Type) u8 {
        return switch (t) {
            .byte, .ascii, .sbyte, .undef => 1,
            .short, .sshort => 2,
            .long, .slong, .float, .ifd => 4,
            .rational, .srational, .double, .long8, .slong8, .ifd8 => 8,
            _ => 0,
        };
    }

    /// Whether the values are integers (UNDEFINED as unsigned bytes: some cameras use it).
    pub fn isInteger(t: Type) bool {
        return switch (t) {
            .byte, .short, .long, .long8, .ifd, .ifd8, .undef, .sbyte, .sshort, .slong, .slong8 => true,
            else => false,
        };
    }

    /// Whether the values are signed integers.
    pub fn isSigned(t: Type) bool {
        return switch (t) {
            .sbyte, .sshort, .slong, .slong8 => true,
            else => false,
        };
    }
};

/// One IFD entry as found in the file.
pub const Entry = struct {
    tag: u16,
    type: Type,
    /// Number of values (not bytes).
    count: u64,
    /// The value field (4 bytes, 8 in BigTIFF): the values when they fit, else their offset.
    field: []const u8,
    /// The value field read as an offset.
    offset: u64,

    /// Size of the values in bytes; null for an unknown type or when it overflows.
    pub fn byteLen(e: Entry) ?u64 {
        const size = e.type.size();
        if (size == 0) return null;
        return std.math.mul(u64, e.count, size) catch null;
    }

    /// Whether the values are in the value field itself.
    pub fn isInline(e: Entry) bool {
        const n = e.byteLen() orelse return false;
        return n <= e.field.len;
    }
};

/// One image file directory: a view of its entry table, with a copy of its container.
pub const Ifd = struct {
    tiff: Tiff,
    /// Where the IFD is.
    offset: u64,
    /// The entry table, a view of the source.
    table: []const u8,
    /// Offset of the next IFD in the chain; 0 at the end.
    next: u64,
    /// Whether the source ends before the `next` field (then `next` is 0).
    next_cut: bool,

    /// Number of entries (1 to `limits.max_ifd_entries`).
    pub fn len(i: Ifd) u16 {
        return @intCast(i.table.len / i.tiff.entrySize());
    }

    /// The entry at `index` (< `len()`), in file order.
    pub fn entry(i: Ifd, index: u16) Entry {
        const size = i.tiff.entrySize();
        const raw = i.table[@as(usize, index) * size ..][0..size];
        const e = i.tiff.endian;
        const count: u64, const field = if (i.tiff.big)
            .{ std.mem.readInt(u64, raw[4..12], e), raw[12..20] }
        else
            .{ std.mem.readInt(u32, raw[4..8], e), raw[8..12] };
        return .{
            .tag = std.mem.readInt(u16, raw[0..2], e),
            .type = @fromBackingInt(std.mem.readInt(u16, raw[2..4], e)),
            .count = count,
            .field = field,
            .offset = readUnsigned(field, e),
        };
    }

    /// The IFD offsets `e` holds: its integers, or for an UNDEFINED value (how old Olympus
    /// maker notes store their sub-IFDs) the one IFD that value is.
    pub fn pointers(i: Ifd, e: Entry, max_count: u64) ?Ints {
        if (e.type == .undef) {
            if (e.isInline()) return null;
            return .{ .data = e.field, .type = if (i.tiff.big) .long8 else .long, .endian = i.tiff.endian };
        }
        return i.intsOf(e, max_count);
    }

    /// The first entry with `t`. Tags are not required to be sorted (files get it wrong).
    pub fn find(i: Ifd, t: u16) ?Entry {
        for (0..i.len()) |k| {
            const index: u16 = @intCast(k);
            const raw = i.table[@as(usize, index) * i.tiff.entrySize() ..][0..2];
            if (std.mem.readInt(u16, raw, i.tiff.endian) == t) return i.entry(index);
        }
        return null;
    }

    /// The bytes of `e`'s values (at most `max_bytes`), or null.
    pub fn data(i: Ifd, e: Entry, max_bytes: u64) ?[]const u8 {
        const n = e.byteLen() orelse return null;
        if (n > max_bytes) return null;
        if (n <= e.field.len) return e.field[0..@intCast(n)];
        return i.tiff.src.slice(e.offset, n) catch null;
    }

    /// The first `max_bytes` bytes of `e`'s values (all of them when fewer), when all its
    /// values are in the source; null otherwise. Reads no more than it returns.
    pub fn prefix(i: Ifd, e: Entry, max_bytes: u64) ?[]const u8 {
        const n = e.byteLen() orelse return null;
        const m = @min(n, max_bytes);
        if (n <= e.field.len) return e.field[0..@intCast(m)];
        if (!i.tiff.src.contains(e.offset, n)) return null;
        return i.tiff.src.slice(e.offset, m) catch null;
    }

    /// `data` of the entry with `t`.
    pub fn bytes(i: Ifd, t: u16, max_bytes: u64) ?[]const u8 {
        return i.data(i.find(t) orelse return null, max_bytes);
    }

    /// `e`'s values as unsigned integers (1 to `max_count`, none negative), or null.
    pub fn intsOf(i: Ifd, e: Entry, max_count: u64) ?Ints {
        if (!e.type.isInteger() or e.count == 0 or e.count > max_count) return null;
        const v: Ints = .{ .data = i.data(e, std.math.maxInt(u64)) orelse return null, .type = e.type, .endian = i.tiff.endian };
        if (e.type.isSigned()) {
            for (0..v.len()) |k| if (readSigned(v.data[k * e.type.size() ..][0..e.type.size()], v.endian) < 0) return null;
        }
        return v;
    }

    /// `intsOf` the entry with `t`.
    pub fn ints(i: Ifd, t: u16, max_count: u64) ?Ints {
        return i.intsOf(i.find(t) orelse return null, max_count);
    }

    /// The first value of the entry with `t` as an unsigned integer, or null.
    pub fn int(i: Ifd, t: u16) ?u64 {
        const e = i.find(t) orelse return null;
        if (!e.type.isInteger()) return null;
        const v: Ints = .{ .data = i.first(e) orelse return null, .type = e.type, .endian = i.tiff.endian };
        if (e.type.isSigned() and readSigned(v.data, v.endian) < 0) return null;
        return v.get(0);
    }

    /// `e`'s values (1 to `max_count`, any numeric type) as reals, or null.
    pub fn realsOf(i: Ifd, e: Entry, max_count: u64) ?Reals {
        if (!isNumeric(e.type) or e.count == 0 or e.count > max_count) return null;
        return .{ .data = i.data(e, std.math.maxInt(u64)) orelse return null, .type = e.type, .endian = i.tiff.endian };
    }

    /// `realsOf` the entry with `t`.
    pub fn reals(i: Ifd, t: u16, max_count: u64) ?Reals {
        return i.realsOf(i.find(t) orelse return null, max_count);
    }

    /// The first value of the entry with `t` as a real, or null.
    pub fn real(i: Ifd, t: u16) ?f64 {
        const e = i.find(t) orelse return null;
        if (!isNumeric(e.type)) return null;
        const v: Reals = .{ .data = i.first(e) orelse return null, .type = e.type, .endian = i.tiff.endian };
        return v.get(0);
    }

    /// The text of the entry with `t` (ASCII, or UNDEFINED used as text), at most `max_bytes`:
    /// up to the first NUL, trailing spaces removed. Null when absent, empty or not text.
    pub fn text(i: Ifd, t: u16, max_bytes: u64) ?[]const u8 {
        const e = i.find(t) orelse return null;
        if (e.type != .ascii and e.type != .undef) return null;
        const d = i.data(e, max_bytes) orelse return null;
        const end = std.mem.indexOfScalar(u8, d, 0) orelse d.len;
        const trimmed = std.mem.trimEnd(u8, d[0..end], " \t");
        return if (trimmed.len == 0) null else trimmed;
    }

    /// The first value of the entry with `t` as a fraction, exactly as stored (RATIONAL,
    /// SRATIONAL; an integer gives n/1). Null when absent or of another type.
    pub fn fraction(i: Ifd, t: u16) ?Fraction {
        const e = i.find(t) orelse return null;
        const one = i.first(e) orelse return null;
        const en = i.tiff.endian;
        return switch (e.type) {
            .rational => .{ .numerator = std.mem.readInt(u32, one[0..4], en), .denominator = std.mem.readInt(u32, one[4..8], en) },
            .srational => .{ .numerator = std.mem.readInt(i32, one[0..4], en), .denominator = std.mem.readInt(i32, one[4..8], en) },
            else => {
                if (!e.type.isInteger()) return null;
                if (e.type.isSigned()) return .{ .numerator = readSigned(one, en), .denominator = 1 };
                return .{ .numerator = std.math.cast(i64, readUnsigned(one, en)) orelse return null, .denominator = 1 };
            },
        };
    }

    /// The bytes of `e`'s first value; null when there is none or it is not in the source.
    fn first(i: Ifd, e: Entry) ?[]const u8 {
        const size = e.type.size();
        if (size == 0 or e.count == 0) return null;
        if (e.isInline()) return e.field[0..size];
        return i.tiff.src.slice(e.offset, size) catch null;
    }
};

/// A RATIONAL or SRATIONAL as stored; the denominator may be 0.
pub const Fraction = struct {
    numerator: i64,
    denominator: i64,

    /// The value; 0 when the denominator is 0.
    pub fn value(f: Fraction) f64 {
        if (f.denominator == 0) return 0;
        return @as(f64, @floatFromInt(f.numerator)) / @as(f64, @floatFromInt(f.denominator));
    }
};

/// The name of `t` among the `pub const` tag numbers of `Tags` (`tag`, `Exif.tag`, ...).
pub fn tagName(comptime Tags: type, t: u16) ?[]const u8 {
    inline for (@typeInfo(Tags).@"struct".decl_names) |name| {
        if (@field(Tags, name) == t) return name;
    }
    return null;
}

/// The TIFF name of a type ("SHORT"), or null for an unknown one.
pub fn typeName(t: Type) ?[]const u8 {
    return switch (t) {
        .byte => "BYTE",
        .ascii => "ASCII",
        .short => "SHORT",
        .long => "LONG",
        .rational => "RATIONAL",
        .sbyte => "SBYTE",
        .undef => "UNDEFINED",
        .sshort => "SSHORT",
        .slong => "SLONG",
        .srational => "SRATIONAL",
        .float => "FLOAT",
        .double => "DOUBLE",
        .ifd => "IFD",
        .long8 => "LONG8",
        .slong8 => "SLONG8",
        .ifd8 => "IFD8",
        _ => null,
    };
}

fn isNumeric(t: Type) bool {
    return t.isInteger() or t == .rational or t == .srational or t == .float or t == .double;
}

/// Unsigned integer values, a view of the source (see `Ifd.intsOf`).
pub const Ints = struct {
    data: []const u8,
    type: Type,
    endian: Endian,

    /// Number of values.
    pub fn len(v: Ints) usize {
        return v.data.len / v.type.size();
    }

    /// The value at `index` (< `len()`).
    pub fn get(v: Ints, index: usize) u64 {
        const size = v.type.size();
        return readUnsigned(v.data[index * size ..][0..size], v.endian);
    }

    /// All values in a new slice, owned by the caller (free with `gpa`).
    pub fn alloc(v: Ints, gpa: Allocator) Allocator.Error![]u64 {
        const out = try gpa.alloc(u64, v.len());
        for (out, 0..) |*o, k| o.* = v.get(k);
        return out;
    }
};

/// Numeric values read as reals, a view of the source (see `Ifd.realsOf`).
pub const Reals = struct {
    data: []const u8,
    type: Type,
    endian: Endian,

    /// Number of values.
    pub fn len(v: Reals) usize {
        return v.data.len / v.type.size();
    }

    /// The value at `index` (< `len()`). A fraction over zero is 0.
    pub fn get(v: Reals, index: usize) f64 {
        const size = v.type.size();
        const one = v.data[index * size ..][0..size];
        const e = v.endian;
        return switch (v.type) {
            .rational => fraction(std.mem.readInt(u32, one[0..4], e), std.mem.readInt(u32, one[4..8], e)),
            .srational => fraction(std.mem.readInt(i32, one[0..4], e), std.mem.readInt(i32, one[4..8], e)),
            .float => @as(f32, @bitCast(std.mem.readInt(u32, one[0..4], e))),
            .double => @bitCast(std.mem.readInt(u64, one[0..8], e)),
            else => if (v.type.isSigned())
                @floatFromInt(readSigned(one, e))
            else
                @floatFromInt(readUnsigned(one, e)),
        };
    }

    /// All values in a new slice, owned by the caller (free with `gpa`).
    pub fn alloc(v: Reals, gpa: Allocator) Allocator.Error![]f64 {
        const out = try gpa.alloc(f64, v.len());
        for (out, 0..) |*o, k| o.* = v.get(k);
        return out;
    }
};

fn fraction(numerator: anytype, denominator: @TypeOf(numerator)) f64 {
    if (denominator == 0) return 0;
    return @as(f64, @floatFromInt(numerator)) / @as(f64, @floatFromInt(denominator));
}

/// An unsigned integer of 1, 2, 4 or 8 bytes.
fn readUnsigned(b: []const u8, e: Endian) u64 {
    return switch (b.len) {
        1 => b[0],
        2 => std.mem.readInt(u16, b[0..2], e),
        4 => std.mem.readInt(u32, b[0..4], e),
        8 => std.mem.readInt(u64, b[0..8], e),
        else => unreachable,
    };
}

/// A signed integer of 1, 2, 4 or 8 bytes.
fn readSigned(b: []const u8, e: Endian) i64 {
    return switch (b.len) {
        1 => @as(i8, @bitCast(b[0])),
        2 => std.mem.readInt(i16, b[0..2], e),
        4 => std.mem.readInt(i32, b[0..4], e),
        8 => std.mem.readInt(i64, b[0..8], e),
        else => unreachable,
    };
}

/// Tag numbers of TIFF 6.0, EXIF pointers and DNG used by the readers. One definition each.
pub const tag = struct {
    pub const new_subfile_type: u16 = 254;
    pub const image_width: u16 = 256;
    pub const image_length: u16 = 257;
    pub const bits_per_sample: u16 = 258;
    pub const compression: u16 = 259;
    pub const photometric: u16 = 262;
    pub const fill_order: u16 = 266;
    pub const image_description: u16 = 270;
    pub const make: u16 = 271;
    pub const model: u16 = 272;
    pub const strip_offsets: u16 = 273;
    pub const orientation: u16 = 274;
    pub const samples_per_pixel: u16 = 277;
    pub const rows_per_strip: u16 = 278;
    pub const strip_byte_counts: u16 = 279;
    pub const x_resolution: u16 = 282;
    pub const y_resolution: u16 = 283;
    pub const planar_configuration: u16 = 284;
    pub const resolution_unit: u16 = 296;
    pub const software: u16 = 305;
    pub const date_time: u16 = 306;
    pub const artist: u16 = 315;
    pub const predictor: u16 = 317;
    pub const color_map: u16 = 320;
    pub const tile_width: u16 = 322;
    pub const tile_length: u16 = 323;
    pub const tile_offsets: u16 = 324;
    pub const tile_byte_counts: u16 = 325;
    pub const sub_ifds: u16 = 330;
    pub const extra_samples: u16 = 338;
    pub const sample_format: u16 = 339;
    pub const jpeg_tables: u16 = 347;
    pub const jpeg_interchange_format: u16 = 513;
    pub const jpeg_interchange_format_length: u16 = 514;
    pub const xmp: u16 = 700;
    pub const cfa_repeat_pattern_dim: u16 = 33421;
    pub const cfa_pattern: u16 = 33422;
    pub const copyright: u16 = 33432;
    pub const exif_ifd: u16 = 34665;
    pub const gps_ifd: u16 = 34853;
    pub const interop_ifd: u16 = 40965;
    pub const dng_version: u16 = 50706;
    pub const cfa_plane_color: u16 = 50710;
    pub const cfa_layout: u16 = 50711;
    pub const linearization_table: u16 = 50712;
    pub const black_level_repeat_dim: u16 = 50713;
    pub const black_level: u16 = 50714;
    pub const black_level_delta_h: u16 = 50715;
    pub const black_level_delta_v: u16 = 50716;
    pub const white_level: u16 = 50717;
    pub const default_crop_origin: u16 = 50719;
    pub const default_crop_size: u16 = 50720;
    pub const color_matrix1: u16 = 50721;
    pub const color_matrix2: u16 = 50722;
    pub const camera_calibration1: u16 = 50723;
    pub const camera_calibration2: u16 = 50724;
    pub const analog_balance: u16 = 50727;
    pub const as_shot_neutral: u16 = 50728;
    pub const as_shot_white_xy: u16 = 50729;
    pub const baseline_exposure: u16 = 50730;
    pub const dng_private_data: u16 = 50740;
    pub const calibration_illuminant1: u16 = 50778;
    pub const calibration_illuminant2: u16 = 50779;
    pub const active_area: u16 = 50829;
    pub const profile_tone_curve: u16 = 50940;
    pub const forward_matrix1: u16 = 50964;
    pub const forward_matrix2: u16 = 50965;
    pub const opcode_list1: u16 = 51008;
    pub const opcode_list2: u16 = 51009;
    pub const opcode_list3: u16 = 51022;
    pub const baseline_exposure_offset: u16 = 51109;
};

comptime {
    expectUniqueTags(tag);
}

/// Compile error when two names of `Tags` share a tag number (a copy-paste error).
pub fn expectUniqueTags(comptime Tags: type) void {
    const names = @typeInfo(Tags).@"struct".decl_names;
    @setEvalBranchQuota(names.len * names.len * 4 + 1000);
    for (names, 0..) |a, i| for (names[i + 1 ..]) |b| {
        if (@field(Tags, a) == @field(Tags, b)) @compileError("tag defined twice: " ++ a ++ ", " ++ b);
    };
}

test {
    _ = @import("tests/tiff_test.zig");
}
