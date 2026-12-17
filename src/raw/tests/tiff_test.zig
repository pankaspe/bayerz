//! Tests of `Tiff`. Files are built by `testing.TiffBuilder`; the representative ones are also
//! the fuzz seeds and the inputs of the mutation and allocation-failure tests.

const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const Endian = std.builtin.Endian;
const core = @import("bz_core");
const Diagnostic = core.Diagnostic;
const limits = core.limits;
const ByteSource = @import("../ByteSource.zig");
const Tiff = @import("../Tiff.zig");
const Builder = @import("../testing.zig").TiffBuilder;
const tag = Tiff.tag;

/// Private tags for value types no standard tag in the list uses.
const tag_doubles: u16 = 0xC001;
const tag_floats: u16 = 0xC002;
const tag_long8: u16 = 0xC003;
const tag_sshorts: u16 = 0xC004;
const tag_sbytes: u16 = 0xC005;

/// A DNG-shaped file: IFD0 with every value type, inline and out of line, a SubIFD, an EXIF
/// IFD and a second IFD in the main chain. Owned by the caller.
fn sampleFile(gpa: Allocator, endian: Endian, big: bool) ![]u8 {
    var b: Builder = try .init(gpa, endian, big);
    defer b.deinit();
    const strip = try b.blob("sensor data");
    const sub = try b.ifd(&.{
        .{ .tag = tag.new_subfile_type, .value = .{ .longs = &.{0} } },
        .{ .tag = tag.image_width, .value = .{ .longs = &.{5184} } },
        .{ .tag = tag.cfa_pattern, .value = .{ .bytes = &.{ 0, 1, 1, 2 } } },
    });
    const exif = try b.ifd(&.{
        .{ .tag = 0x829A, .value = .{ .rationals = &.{.{ 1, 250 }} } }, // ExposureTime
    });
    const ifd0 = try b.ifd(&.{
        .{ .tag = tag.new_subfile_type, .value = .{ .longs = &.{1} } },
        .{ .tag = tag.image_width, .value = .{ .shorts = &.{256} } },
        .{ .tag = tag.image_length, .value = .{ .longs = &.{171} } },
        .{ .tag = tag.bits_per_sample, .value = .{ .shorts = &.{ 8, 8, 8 } } },
        .{ .tag = tag.make, .value = .{ .ascii = "OM Digital Solutions\x00" } },
        .{ .tag = tag.strip_offsets, .value = .{ .longs = &.{ @intCast(strip), 2, 3 } } },
        .{ .tag = tag.sub_ifds, .value = .{ .ifds = &.{sub} } },
        .{ .tag = tag.exif_ifd, .value = .{ .longs = &.{@intCast(exif)} } },
        .{ .tag = tag.dng_version, .value = .{ .bytes = &.{ 1, 4, 0, 0 } } },
        .{ .tag = tag.as_shot_neutral, .value = .{ .rationals = &.{ .{ 1, 2 }, .{ 3, 4 }, .{ 5, 0 } } } },
        .{ .tag = tag.color_matrix1, .value = .{ .srationals = &.{ .{ -1, 2 }, .{ 3, 4 } } } },
        .{ .tag = tag.baseline_exposure, .value = .{ .srationals = &.{.{ -3, 2 }} } },
        .{ .tag = tag_doubles, .value = .{ .doubles = &.{ 1.5, -0.25 } } },
        .{ .tag = tag_floats, .value = .{ .floats = &.{0.5} } },
        .{ .tag = tag_long8, .value = .{ .long8s = &.{1 << 40} } },
        .{ .tag = tag_sshorts, .value = .{ .sshorts = &.{ 7, -1 } } },
        .{ .tag = tag_sbytes, .value = .{ .sbytes = &.{ 1, 2 } } },
    });
    const ifd1 = try b.ifd(&.{.{ .tag = tag.image_width, .value = .{ .shorts = &.{16} } }});
    b.setNext(ifd0, ifd1);
    b.setFirstIfd(ifd0);
    return b.finish();
}

/// Reads everything a reader could ask of a container: header, chain, tree, every entry with
/// every typed accessor. The fuzz, mutation and allocation-failure tests run it.
fn exercise(gpa: Allocator, bytes: []const u8) !void {
    const src: ByteSource = .init(bytes);
    var d: Diagnostic = .{ .reason = "" };
    const t = Tiff.open(src, .{ .raw_magics = true }, &d) catch
        // Not a TIFF: read it as a maker note would be, from offset 8.
        Tiff.headless(src, .big, 8);

    var buf: [limits.max_ifd_chain]Tiff.Ifd = undefined;
    const c = t.chain(&buf, &d);
    if (c.stop != .end) try testing.expect(d.reason.len != 0);

    var v: Exercise = .{ .gpa = gpa };
    const r = t.walk(&v, .{}, &d);
    try testing.expect(r.visited == v.visited);
    try testing.expect(r.visited <= limits.max_ifd_tree);
    return v.failed orelse {};
}

const Exercise = struct {
    gpa: Allocator,
    visited: u16 = 0,
    failed: ?Allocator.Error = null,

    pub fn visit(v: *Exercise, ifd: Tiff.Ifd, place: Tiff.Place) void {
        std.debug.assert(place.depth <= limits.max_ifd_depth);
        v.visited += 1;
        for (0..ifd.len()) |k| {
            const e = ifd.entry(@intCast(k));
            if (ifd.data(e, 1 << 20)) |d| std.debug.assert(d.len == e.byteLen().?);
            if (ifd.intsOf(e, 4096)) |ints| {
                const all = ints.alloc(v.gpa) catch |err| {
                    v.failed = err;
                    return;
                };
                defer v.gpa.free(all);
                std.debug.assert(all.len == e.count);
            }
            if (ifd.realsOf(e, 4096)) |reals| {
                const all = reals.alloc(v.gpa) catch |err| {
                    v.failed = err;
                    return;
                };
                defer v.gpa.free(all);
                for (all) |x| std.mem.doNotOptimizeAway(x);
            }
            _ = ifd.int(e.tag);
            _ = ifd.real(e.tag);
        }
    }
};

/// Counts visits per depth.
const Depths = struct {
    per_depth: [limits.max_ifd_depth + 1]u16 = @splat(0),

    pub fn visit(v: *Depths, _: Tiff.Ifd, place: Tiff.Place) void {
        v.per_depth[place.depth] += 1;
    }
};

test "classic and BigTIFF, both byte orders: every value type, inline and out of line" {
    for ([_]Endian{ .little, .big }) |endian| for ([_]bool{ false, true }) |big| {
        const file = try sampleFile(testing.allocator, endian, big);
        defer testing.allocator.free(file);

        const t = try Tiff.open(.init(file), .{}, null);
        try testing.expectEqual(endian, t.endian);
        try testing.expectEqual(big, t.big);
        try testing.expectEqual(if (big) Tiff.Kind.big_tiff else .tiff, t.kind);

        var buf: [4]Tiff.Ifd = undefined;
        const c = t.chain(&buf, null);
        try testing.expectEqual(.end, c.stop);
        try testing.expectEqual(2, c.ifds.len);
        const ifd0 = c.ifds[0];
        try testing.expectEqual(17, ifd0.len());
        try testing.expectEqual(16, c.ifds[1].int(tag.image_width).?);
        try testing.expect(!c.ifds[1].next_cut);

        try testing.expectEqual(256, ifd0.int(tag.image_width).?);
        try testing.expectEqual(171, ifd0.int(tag.image_length).?);
        const bits = ifd0.ints(tag.bits_per_sample, 3).?;
        try testing.expectEqual(3, bits.len());
        try testing.expectEqual(8, bits.get(2));
        // 6 bytes: out of line in classic, inline in BigTIFF.
        try testing.expectEqual(big, ifd0.find(tag.bits_per_sample).?.isInline());
        try testing.expectEqualStrings("OM Digital Solutions\x00", ifd0.bytes(tag.make, 64).?);
        try testing.expectEqualStrings("sensor data", t.src.slice(ifd0.int(tag.strip_offsets).?, 11) catch unreachable);
        try testing.expectEqualSlices(u8, &.{ 1, 4, 0, 0 }, ifd0.bytes(tag.dng_version, 4).?);

        const neutral = ifd0.reals(tag.as_shot_neutral, 3).?;
        try testing.expectEqual(0.5, neutral.get(0));
        try testing.expectEqual(0.75, neutral.get(1));
        try testing.expectEqual(0.0, neutral.get(2)); // a fraction over zero is 0
        const matrix = ifd0.reals(tag.color_matrix1, 9).?;
        try testing.expectEqual(-0.5, matrix.get(0));
        try testing.expectEqual(-1.5, ifd0.real(tag.baseline_exposure).?);
        const doubles = ifd0.reals(tag_doubles, 2).?;
        try testing.expectEqual(-0.25, doubles.get(1));
        try testing.expectEqual(0.5, ifd0.real(tag_floats).?);
        try testing.expectEqual(1 << 40, ifd0.int(tag_long8).?);
        try testing.expectEqual(1 << 40, ifd0.real(tag_long8).?);
        // Signed integers: as reals always; as unsigned integers only when none is negative.
        try testing.expectEqual(-1.0, ifd0.reals(tag_sshorts, 2).?.get(1));
        try testing.expectEqual(null, ifd0.ints(tag_sshorts, 2));
        try testing.expectEqual(7, ifd0.int(tag_sshorts).?); // only the first is read
        try testing.expectEqual(2, ifd0.ints(tag_sbytes, 2).?.get(1));

        // The tree: IFD0, IFD1 at depth 0; the SubIFD and EXIF IFD at depth 1.
        var depths: Depths = .{};
        const r = t.walk(&depths, .{}, null);
        try testing.expect(r.clean());
        try testing.expectEqual(4, r.visited);
        try testing.expectEqual(2, depths.per_depth[0]);
        try testing.expectEqual(2, depths.per_depth[1]);
    };
}

test "typed reads return nothing on any mismatch" {
    const file = try sampleFile(testing.allocator, .little, false);
    defer testing.allocator.free(file);
    const t = try Tiff.open(.init(file), .{}, null);
    const ifd0 = try t.ifd(t.first_ifd, null);

    try testing.expectEqual(null, ifd0.find(0xFFFF)); // missing
    try testing.expectEqual(null, ifd0.int(0xFFFF));
    try testing.expectEqual(null, ifd0.bytes(0xFFFF, 100));
    try testing.expectEqual(null, ifd0.ints(tag.bits_per_sample, 2)); // more than max_count
    try testing.expectEqual(null, ifd0.reals(tag.as_shot_neutral, 2));
    try testing.expectEqual(null, ifd0.bytes(tag.make, 20)); // 21 bytes > 20
    try testing.expectEqual(null, ifd0.ints(tag.as_shot_neutral, 3)); // RATIONAL is not an integer
    try testing.expectEqual(null, ifd0.int(tag.baseline_exposure));
    try testing.expectEqual(null, ifd0.ints(tag.make, 64)); // ASCII is not a number
    try testing.expectEqual(null, ifd0.real(tag.make));
}

test "malformed entries: unknown types, zero and absurd counts, data outside the source" {
    for ([_]bool{ false, true }) |big| {
        var b: Builder = try .init(testing.allocator, .little, big);
        defer b.deinit();
        const huge: u64 = if (big) 1 << 61 else std.math.maxInt(u32);
        const at = try b.ifd(&.{
            .{ .tag = 1, .value = .{ .raw = .{ .type = 99, .count = 1, .data = &.{ 1, 0, 0, 0 } } } },
            .{ .tag = 2, .value = .{ .raw = .{ .type = 4, .count = 0, .data = &.{} } } },
            .{ .tag = 3, .value = .{ .raw = .{ .type = 4, .count = huge, .data = &.{ 0x10, 0, 0, 0 } } } },
            // 2^61 doubles are 2^64 bytes: the size overflows u64 and must not wrap to 0.
            .{ .tag = 4, .value = .{ .raw = .{ .type = 12, .count = if (big) 1 << 61 else 1 << 29, .data = &.{} } } },
            // Three LONGs (out of line in both layouts) past the end of the file.
            .{ .tag = 5, .value = .{ .raw = .{ .type = 4, .count = 3, .data = &.{ 0xF0, 0xFF, 0xFF, 0x7F } } } },
            .{ .tag = 6, .value = .{ .raw = .{ .type = 3, .count = 0x8000_0000, .data = &.{ 8, 0, 0, 0 } } } },
        });
        b.setFirstIfd(at);
        const file = try b.finish();
        defer testing.allocator.free(file);
        const ifd = try (try Tiff.open(.init(file), .{}, null)).ifd(at, null);

        const unknown = ifd.find(1).?;
        try testing.expectEqual(@as(Tiff.Type, @fromBackingInt(99)), unknown.type);
        try testing.expectEqual(0, unknown.type.size());
        try testing.expect(!unknown.isInline());
        try testing.expectEqual(null, ifd.bytes(1, 1 << 20));
        try testing.expectEqual(null, ifd.int(1));
        try testing.expectEqual(null, ifd.real(1));

        try testing.expectEqualSlices(u8, &.{}, ifd.bytes(2, 0).?); // no values: no bytes
        try testing.expectEqual(null, ifd.ints(2, 10));
        try testing.expectEqual(null, ifd.int(2));

        try testing.expect(!ifd.find(3).?.isInline());
        try testing.expectEqual(null, ifd.ints(3, std.math.maxInt(u64)));
        try testing.expectEqual(null, ifd.bytes(3, std.math.maxInt(u64)));

        if (big) try testing.expectEqual(null, ifd.find(4).?.byteLen());
        try testing.expectEqual(null, ifd.reals(4, std.math.maxInt(u64)));

        try testing.expectEqual(null, ifd.ints(5, 3));
        try testing.expectEqual(null, ifd.int(5));
        try testing.expectEqual(null, ifd.ints(6, std.math.maxInt(u64)));
    }
}

test "headers: byte order, magics, BigTIFF fields, raw magics only when asked" {
    var d: Diagnostic = .{ .reason = "" };
    try testing.expectError(error.NotTiff, Tiff.open(.init("II*\x00\x08\x00\x00"), .{}, &d));
    try testing.expectEqualStrings("shorter than a tiff header", d.reason);
    try testing.expectError(error.NotTiff, Tiff.open(.init("IM*\x00\x08\x00\x00\x00"), .{}, &d));
    try testing.expectEqualStrings("no tiff byte order mark", d.reason);
    try testing.expectError(error.NotTiff, Tiff.open(.init("FUJIFILMCCD-RAW 0201"), .{}, &d));
    try testing.expectEqualStrings("a Fujifilm RAF (only ORF, RW2 and DNG are read so far)", d.reason);
    try testing.expectError(error.NotTiff, Tiff.open(.init("MM*\x00\x00\x00\x00\x08"), .{}, &d)); // 42 read big-endian is 0x2a00
    try testing.expectEqualStrings("unknown tiff magic", d.reason);
    try testing.expectEqual(0x2a00, d.value);
    try testing.expectError(error.NotTiff, Tiff.open(.init("FUJIFILMCCD-RAW "), .{ .raw_magics = true }, &d));

    const be = try Tiff.open(.init("MM\x00*\x00\x00\x00\x08"), .{}, null);
    try testing.expectEqual(.big, be.endian);
    try testing.expectEqual(8, be.first_ifd);

    // BigTIFF: offset size 8, reserved 0, 8-byte first offset.
    const bt = try Tiff.open(.init("II+\x00\x08\x00\x00\x00\x10\x00\x00\x00\x00\x00\x00\x01"), .{}, null);
    try testing.expect(bt.big);
    try testing.expectEqual(0x0100_0000_0000_0010, bt.first_ifd);
    try testing.expectError(error.NotTiff, Tiff.open(.init("II+\x00\x04\x00\x00\x00\x10\x00\x00\x00\x00\x00\x00\x00"), .{}, &d));
    try testing.expectEqualStrings("bigtiff offset size is not 8", d.reason);
    try testing.expectError(error.NotTiff, Tiff.open(.init("MM\x00+\x00\x08\x00\x01\x00\x00\x00\x00\x00\x00\x00\x10"), .{}, &d));
    try testing.expectEqualStrings("bigtiff reserved field is not 0", d.reason);
    try testing.expectError(error.NotTiff, Tiff.open(.init("II+\x00\x08\x00\x00\x00\x10\x00"), .{}, &d));
    try testing.expectEqualStrings("shorter than a bigtiff header", d.reason);

    const cases = [_]struct { head: []const u8, kind: Tiff.Kind, endian: Endian }{
        .{ .head = "IIRO\x08\x00\x00\x00", .kind = .orf, .endian = .little },
        .{ .head = "IIRS\x08\x00\x00\x00", .kind = .orf, .endian = .little },
        .{ .head = "MMOR\x00\x00\x00\x08", .kind = .orf, .endian = .big },
        .{ .head = "IIU\x00\x08\x00\x00\x00", .kind = .rw2, .endian = .little },
    };
    for (cases) |case| {
        try testing.expectError(error.NotTiff, Tiff.open(.init(case.head), .{}, &d));
        try testing.expectEqualStrings("camera raw magic not accepted here", d.reason);
        const t = try Tiff.open(.init(case.head), .{ .raw_magics = true }, null);
        try testing.expectEqual(case.kind, t.kind);
        try testing.expectEqual(case.endian, t.endian);
        try testing.expectEqual(8, t.first_ifd);
        try testing.expect(!t.big);
    }
    // Only the listed raw magics: "MMRO" (ORF's letters in the wrong order) is not one.
    try testing.expectError(error.NotTiff, Tiff.open(.init("MMRO\x00\x00\x00\x08"), .{ .raw_magics = true }, &d));
    try testing.expectEqualStrings("unknown tiff magic", d.reason);
}

test "IFDs: no entries, over the entry limit, outside the data, cut after the entries" {
    var d: Diagnostic = .{ .reason = "" };
    const empty = "II*\x00\x08\x00\x00\x00\x00\x00\x00\x00\x00\x00";
    const t0 = try Tiff.open(.init(empty), .{}, null);
    try testing.expectError(error.InvalidIfd, t0.ifd(8, &d));
    try testing.expectEqualStrings("ifd has no entries", d.reason);
    try testing.expectError(error.InvalidIfd, t0.ifd(13, &d)); // the count is cut
    try testing.expectEqualStrings("ifd outside the data", d.reason);
    try testing.expectError(error.InvalidIfd, t0.ifd(std.math.maxInt(u64), &d));
    try testing.expectError(error.InvalidIfd, t0.ifd(std.math.maxInt(u64) - 1, &d));

    // Over the limit, both layouts (the BigTIFF count is 8 bytes: a full u64 must not wrap).
    var over: [16]u8 = "II*\x00\x08\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00".*;
    std.mem.writeInt(u16, over[8..10], limits.max_ifd_entries + 1, .little);
    try testing.expectError(error.InvalidIfd, (try Tiff.open(.init(&over), .{}, null)).ifd(8, &d));
    try testing.expectEqualStrings("ifd entry count over limit", d.reason);
    try testing.expectEqual(limits.max_ifd_entries + 1, d.value);
    var big_over: [24]u8 = @splat(0xFF);
    @memcpy(big_over[0..16], "II+\x00\x08\x00\x00\x00\x10\x00\x00\x00\x00\x00\x00\x00");
    try testing.expectError(error.InvalidIfd, (try Tiff.open(.init(&big_over), .{}, null)).ifd(16, &d));
    try testing.expectEqualStrings("ifd entry count over limit", d.reason);

    // Exactly at the limit, but the entries are not in the data.
    std.mem.writeInt(u16, over[8..10], limits.max_ifd_entries, .little);
    try testing.expectError(error.InvalidIfd, (try Tiff.open(.init(&over), .{}, null)).ifd(8, &d));
    try testing.expectEqualStrings("ifd entries outside the data", d.reason);

    // A block that ends right after the entries (small EXIF blocks do): no next, chain ends.
    const file = try sampleFile(testing.allocator, .little, false);
    defer testing.allocator.free(file);
    const t = try Tiff.open(.init(file), .{}, null);
    const ifd0 = try t.ifd(t.first_ifd, null);
    const end_of_entries = ifd0.offset + 2 + @as(u64, ifd0.len()) * 12;
    const cut = try Tiff.open(.init(file[0..@intCast(end_of_entries)]), .{}, null);
    const ifd = try cut.ifd(cut.first_ifd, null);
    try testing.expect(ifd.next_cut);
    try testing.expectEqual(0, ifd.next);
    var buf: [4]Tiff.Ifd = undefined;
    const c = cut.chain(&buf, null);
    try testing.expectEqual(.end, c.stop);
    try testing.expectEqual(1, c.ifds.len);
    // Values after the cut are not there; inline ones still are.
    try testing.expectEqual(256, ifd.int(tag.image_width).?);
    try testing.expectEqual(null, ifd.bytes(tag.make, 64));
}

/// A chain of `n` one-entry IFDs; `loop_to` (when not null) links the last back to that one.
fn chainFile(gpa: Allocator, n: usize, loop_to: ?usize) ![]u8 {
    var b: Builder = try .init(gpa, .big, false);
    defer b.deinit();
    var offsets: [80]u64 = undefined;
    for (0..n) |k| offsets[k] = try b.ifd(&.{.{ .tag = tag.image_width, .value = .{ .shorts = &.{@intCast(k)} } }});
    for (0..n - 1) |k| b.setNext(offsets[k], offsets[k + 1]);
    if (loop_to) |k| b.setNext(offsets[n - 1], offsets[k]);
    b.setFirstIfd(offsets[0]);
    return b.finish();
}

test "chains: end, loops, the length limit, the buffer, a broken link" {
    const gpa = testing.allocator;
    var buf: [limits.max_ifd_chain + 8]Tiff.Ifd = undefined;
    var d: Diagnostic = .{ .reason = "" };

    const self_loop = try chainFile(gpa, 1, 0);
    defer gpa.free(self_loop);
    var c = (try Tiff.open(.init(self_loop), .{}, null)).chain(&buf, &d);
    try testing.expectEqual(.loop, c.stop);
    try testing.expectEqual(1, c.ifds.len);
    try testing.expectEqualStrings("ifd chain loops", d.reason);

    const loop = try chainFile(gpa, 5, 2);
    defer gpa.free(loop);
    c = (try Tiff.open(.init(loop), .{}, null)).chain(&buf, &d);
    try testing.expectEqual(.loop, c.stop);
    try testing.expectEqual(5, c.ifds.len);
    try testing.expectEqual(4, c.ifds[4].int(tag.image_width).?);

    const long = try chainFile(gpa, limits.max_ifd_chain + 1, null);
    defer gpa.free(long);
    const t = try Tiff.open(.init(long), .{}, null);
    c = t.chain(&buf, &d);
    try testing.expectEqual(.limit, c.stop);
    try testing.expectEqual(limits.max_ifd_chain, c.ifds.len);
    try testing.expectEqualStrings("ifd chain over limit", d.reason);
    c = t.chain(buf[0..3], null);
    try testing.expectEqual(.limit, c.stop);
    try testing.expectEqual(3, c.ifds.len);
    c = t.chain(buf[0..0], null);
    try testing.expectEqual(0, c.ifds.len);
    var depths: Depths = .{};
    const r = t.walk(&depths, .{}, &d);
    try testing.expectEqual(limits.max_ifd_chain, r.visited);
    try testing.expectEqual(1, r.cut);

    const exact = try chainFile(gpa, limits.max_ifd_chain, null);
    defer gpa.free(exact);
    c = (try Tiff.open(.init(exact), .{}, null)).chain(&buf, null);
    try testing.expectEqual(.end, c.stop);
    try testing.expectEqual(limits.max_ifd_chain, c.ifds.len);

    // A next link into the void.
    const broken = try gpa.dupe(u8, loop);
    defer gpa.free(broken);
    var tb = try Tiff.open(.init(broken), .{}, null);
    const ifd1 = try tb.ifd((try tb.ifd(tb.first_ifd, null)).next, null);
    const link: usize = @intCast(ifd1.offset + 2 + 12);
    std.mem.writeInt(u32, broken[link..][0..4], 0xFFFF_FFF0, .big);
    tb = try Tiff.open(.init(broken), .{}, null);
    c = tb.chain(&buf, &d);
    try testing.expectEqual(.invalid, c.stop);
    try testing.expectEqual(2, c.ifds.len);
    try testing.expectEqualStrings("ifd outside the data", d.reason);
    try testing.expectEqual(0xFFFF_FFF0, d.offset);

    // No IFD at all.
    c = (try Tiff.open(.init("II*\x00\x00\x00\x00\x00"), .{}, null)).chain(&buf, null);
    try testing.expectEqual(.end, c.stop);
    try testing.expectEqual(0, c.ifds.len);
}

test "walk: loops through child tags, unreadable pointers, depth and tree limits" {
    const gpa = testing.allocator;
    var d: Diagnostic = .{ .reason = "" };

    // A SubIFD pointing back at IFD0, an EXIF pointer that is ASCII, a GPS pointer into the void.
    {
        var b: Builder = try .init(gpa, .little, false);
        defer b.deinit();
        const ifd0 = try b.ifd(&.{
            .{ .tag = tag.image_width, .value = .{ .shorts = &.{1} } },
            .{ .tag = tag.sub_ifds, .value = .{ .ifds = &.{ 0, 0 } } }, // patched below
            .{ .tag = tag.exif_ifd, .value = .{ .ascii = "no" } },
            .{ .tag = tag.gps_ifd, .value = .{ .longs = &.{0x7FFF_0000} } },
        });
        const sub = try b.ifd(&.{
            .{ .tag = tag.image_width, .value = .{ .shorts = &.{2} } },
            .{ .tag = tag.sub_ifds, .value = .{ .ifds = &.{ifd0} } },
        });
        b.setFirstIfd(ifd0);
        const file = try b.finish();
        defer gpa.free(file);
        // Point both SubIFDs at `sub`: the second one is a revisit.
        const t = try Tiff.open(.init(file), .{}, null);
        const e = (try t.ifd(ifd0, null)).find(tag.sub_ifds).?;
        const list: usize = @intCast(e.offset);
        std.mem.writeInt(u32, file[list..][0..4], @intCast(sub), .little);
        std.mem.writeInt(u32, file[list + 4 ..][0..4], @intCast(sub), .little);

        var depths: Depths = .{};
        const r = t.walk(&depths, .{}, &d);
        try testing.expectEqual(2, r.visited);
        try testing.expectEqual(2, r.revisits); // sub → IFD0, and the second SubIFD entry
        try testing.expectEqual(2, r.invalid); // EXIF as ASCII, GPS into the void
        try testing.expect(!r.clean());
        try testing.expectEqualStrings("ifd reached twice", d.reason); // the first anomaly
    }

    // A nesting deeper than the limit: IFD0 → sub1 → ... each one SubIFD of the previous.
    {
        var b: Builder = try .init(gpa, .big, true);
        defer b.deinit();
        var child: u64 = try b.ifd(&.{.{ .tag = tag.image_width, .value = .{ .shorts = &.{9} } }});
        for (0..limits.max_ifd_depth + 1) |_| {
            child = try b.ifd(&.{.{ .tag = tag.sub_ifds, .value = .{ .ifds = &.{child} } }});
        }
        b.setFirstIfd(child);
        const file = try b.finish();
        defer gpa.free(file);
        var depths: Depths = .{};
        const r = (try Tiff.open(.init(file), .{}, null)).walk(&depths, .{}, &d);
        try testing.expectEqual(limits.max_ifd_depth + 1, r.visited);
        try testing.expectEqual(1, r.cut);
        try testing.expectEqualStrings("ifd tree too deep", d.reason);
        for (depths.per_depth) |n| try testing.expectEqual(1, n);
    }

    // More IFDs than the tree limit: IFD0 with 64 SubIFDs, each with a 4-long chain.
    {
        var b: Builder = try .init(gpa, .little, false);
        defer b.deinit();
        var subs: [limits.max_ifd_chain]u64 = undefined;
        for (&subs) |*s| {
            var prev: u64 = 0;
            for (0..4) |_| {
                const at = try b.ifd(&.{.{ .tag = tag.image_width, .value = .{ .shorts = &.{3} } }});
                if (prev != 0) b.setNext(prev, at) else s.* = at;
                prev = at;
            }
        }
        b.setFirstIfd(try b.ifd(&.{.{ .tag = tag.sub_ifds, .value = .{ .ifds = &subs } }}));
        const file = try b.finish();
        defer gpa.free(file);
        var depths: Depths = .{};
        const r = (try Tiff.open(.init(file), .{}, null)).walk(&depths, .{}, &d);
        try testing.expectEqual(limits.max_ifd_tree, r.visited);
        try testing.expect(r.cut >= 1);
        try testing.expectEqualStrings("ifd tree over limit", d.reason);
    }
}

test "headless containers (maker notes) and the RW2 layout" {
    const gpa = testing.allocator;
    // A maker note: a vendor prefix, then an IFD whose offsets count from the note's start.
    const inner = try sampleFile(gpa, .big, false);
    defer gpa.free(inner);
    const note = try std.mem.concat(gpa, u8, &.{ "OM SYSTEM\x00\x00\x00", inner });
    defer gpa.free(note);
    const first = std.mem.readInt(u32, inner[4..8], .big);
    const t = Tiff.headless(try ByteSource.init(note).sub(12, inner.len), .big, first);
    try testing.expectEqual(.headless, t.kind);
    const ifd0 = try t.ifd(t.first_ifd, null);
    try testing.expectEqualStrings("OM Digital Solutions\x00", ifd0.bytes(tag.make, 64).?);
    var depths: Depths = .{};
    try testing.expectEqual(4, t.walk(&depths, .{}, null).visited);

    // RW2: TIFF's structure with magic 0x55 and Panasonic's own tags in IFD0 (sensor borders).
    var b: Builder = try .initMagic(gpa, .little, "IIU\x00");
    defer b.deinit();
    const ifd = try b.ifd(&.{
        .{ .tag = 0x04, .value = .{ .shorts = &.{8} } },
        .{ .tag = 0x05, .value = .{ .shorts = &.{16} } },
        .{ .tag = 0x06, .value = .{ .shorts = &.{3480} } },
        .{ .tag = 0x07, .value = .{ .shorts = &.{4640} } },
        .{ .tag = 0x2F, .value = .{ .shorts = &.{12} } },
    });
    b.setFirstIfd(ifd);
    const rw2 = try b.finish();
    defer gpa.free(rw2);
    try testing.expectError(error.NotTiff, Tiff.open(.init(rw2), .{}, null));
    const r = try Tiff.open(.init(rw2), .{ .raw_magics = true }, null);
    try testing.expectEqual(.rw2, r.kind);
    const p = try r.ifd(r.first_ifd, null);
    try testing.expectEqual(4640, p.int(0x07).?);
    try testing.expectEqual(12, p.int(0x2F).?);
}

/// The representative inputs: each layout and byte order, plus raw magics. Owned, freed by
/// `freeSamples`.
fn samples(gpa: Allocator) ![5][]u8 {
    var out: [5][]u8 = undefined;
    var n: usize = 0;
    errdefer for (out[0..n]) |s| gpa.free(s);
    for ([_]Endian{ .little, .big }) |endian| for ([_]bool{ false, true }) |big| {
        out[n] = try sampleFile(gpa, endian, big);
        n += 1;
    };
    out[n] = try gpa.dupe(u8, out[0]);
    @memcpy(out[n][0..4], "IIRO");
    return out;
}

fn freeSamples(gpa: Allocator, s: *const [5][]u8) void {
    for (s) |x| gpa.free(x);
}

test "every byte set to 0xFF, and the file cut anywhere: never a crash or a leak" {
    const gpa = testing.allocator;
    const files = try samples(gpa);
    defer freeSamples(gpa, &files);
    for (files) |file| {
        const bent = try gpa.dupe(u8, file);
        defer gpa.free(bent);
        for (0..file.len) |k| {
            bent[k] = 0xFF;
            try exercise(gpa, bent);
            bent[k] = file[k];
        }
        for (0..file.len) |cut| try exercise(gpa, file[0..cut]);
    }
}

test "allocation failure: reported as such, nothing leaked" {
    const gpa = testing.allocator;
    const files = try samples(gpa);
    defer freeSamples(gpa, &files);
    for (files) |file| try core.testing.expectAllocationFailureSafe(exercise, file);
}

test "fuzz: the container, its chain, its tree, every typed read" {
    const gpa = testing.allocator;
    const files = try samples(gpa);
    defer freeSamples(gpa, &files);
    var seeds: [files.len][]const u8 = undefined;
    for (&seeds, files) |*s, f| s.* = f;
    try core.testing.fuzzParser(exercise, &seeds);
}

test "prefix: the first bytes of an entry, only when all of it is in the file" {
    var b: Builder = try .init(testing.allocator, .little, false);
    defer b.deinit();
    const at = try b.ifd(&.{
        .{ .tag = 1, .value = .{ .ascii = "a long text, stored after the IFD\x00" } },
        .{ .tag = 2, .value = .{ .shorts = &.{ 7, 8 } } }, // inline
    });
    b.setFirstIfd(at);
    const file = try b.finish();
    defer testing.allocator.free(file);
    const t = try Tiff.open(.init(file), .{}, null);
    const ifd = try t.ifd(t.first_ifd, null);
    try testing.expectEqualStrings("a long", ifd.prefix(ifd.find(1).?, 6).?);
    try testing.expectEqualStrings("a long text, stored after the IFD\x00", ifd.prefix(ifd.find(1).?, 1000).?);
    try testing.expectEqualSlices(u8, &.{ 7, 0 }, ifd.prefix(ifd.find(2).?, 2).?);
    // The text's end cut off the file: refused even for a prefix that is there.
    const cut = try Tiff.open(.init(file[0 .. file.len - 1]), .{}, null);
    const short = try cut.ifd(cut.first_ifd, null);
    try testing.expectEqual(null, short.prefix(short.find(1).?, 6));
}

test "walk: hundreds of thousands of pointer attempts are counted, never overflow" {
    // 200 IFDs, each with 6 pointer tags of 64 offsets to one shared IFD: 76 800 revisits,
    // more than 16 bits hold.
    const gpa = testing.allocator;
    var b: Builder = try .init(gpa, .little, false);
    defer b.deinit();
    const shared = try b.ifd(&.{.{ .tag = 1, .value = .{ .shorts = &.{0} } }});
    const back: [64]u64 = @splat(shared);
    const pointer_tags = [_]u16{ 0xF000, 0xF001, 0xF002, 0xF003, 0xF004, 0xF005 };
    var fields: [pointer_tags.len]Builder.Field = undefined;
    for (&fields, pointer_tags) |*f, t| f.* = .{ .tag = t, .value = .{ .ifds = &back } };
    var children: [200]u64 = undefined;
    for (&children) |*c| c.* = try b.ifd(&fields);
    // IFD0 points to the 200, 64 per tag.
    var top: [4]Builder.Field = undefined;
    for (&top, 0..) |*f, k| f.* = .{ .tag = pointer_tags[k], .value = .{ .ifds = children[k * 64 .. @min(children.len, (k + 1) * 64)] } };
    b.setFirstIfd(try b.ifd(&top));
    const file = try b.finish();
    defer gpa.free(file);

    const t = try Tiff.open(.init(file), .{}, null);
    const Count = struct {
        n: u32 = 0,
        pub fn visit(c: *@This(), _: Tiff.Ifd, _: Tiff.Place) void {
            c.n += 1;
        }
    };
    var count: Count = .{};
    const r = t.walk(&count, .{ .child_tags = &pointer_tags }, null);
    try testing.expect(r.revisits + r.cut > std.math.maxInt(u16));
    try testing.expectEqual(@as(u32, r.visited), count.n);
}
