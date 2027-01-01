const std = @import("std");
const core = @import("bz_core");
const thumbs = @import("../thumbs.zig");
const testing = std.testing;
const gpa = testing.allocator;

fn sample(pixels: []u8) thumbs.Thumb {
    for (pixels, 0..) |*p, i| p.* = @truncate(i *% 37);
    return .{ .kind = .camera, .width = 4, .height = 3, .edit = 0x1234_5678_9abc_def1, .pixels = pixels };
}

fn encoded(t: thumbs.Thumb) !std.Io.Writer.Allocating {
    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    try thumbs.write(t, &out.writer);
    return out;
}

test "a thumbnail written is read back the same" {
    var px: [4 * 3 * 3]u8 = undefined;
    const t = sample(&px);
    var out = try encoded(t);
    defer out.deinit();
    const back = try thumbs.parse(out.written());
    try testing.expectEqual(t.kind, back.kind);
    try testing.expectEqual(t.width, back.width);
    try testing.expectEqual(t.height, back.height);
    try testing.expectEqual(t.edit, back.edit);
    try testing.expectEqualSlices(u8, t.pixels, back.pixels);
    try testing.expectEqual(@as(usize, 18 + px.len + 4), out.written().len);
}

test "a damaged, cut or lengthened thumbnail is refused" {
    var px: [4 * 3 * 3]u8 = undefined;
    var out = try encoded(sample(&px));
    defer out.deinit();
    const good = out.written();
    // Each byte changed is caught: the header by its checks or the CRC, the pixels by the CRC.
    for (0..good.len) |i| {
        const bad = try gpa.dupe(u8, good);
        defer gpa.free(bad);
        bad[i] ^= 0x40;
        try testing.expectError(error.InvalidThumb, thumbs.parse(bad));
    }
    try testing.expectError(error.InvalidThumb, thumbs.parse(good[0 .. good.len - 1]));
    const longer = try std.mem.concat(gpa, u8, &.{ good, "x" });
    defer gpa.free(longer);
    try testing.expectError(error.InvalidThumb, thumbs.parse(longer));
    try testing.expectError(error.InvalidThumb, thumbs.parse(""));
}

test "sizes out of range and unknown kinds are refused even with a right CRC" {
    var px: [3]u8 = .{ 1, 2, 3 };
    var out = try encoded(.{ .kind = .render, .width = 1, .height = 1, .edit = 0, .pixels = &px });
    defer out.deinit();
    const Reseal = struct {
        fn of(bytes: []u8) void {
            std.mem.writeInt(u32, bytes[bytes.len - 4 ..][0..4], std.hash.Crc32.hash(bytes[0 .. bytes.len - 4]), .little);
        }
    };
    const b = try gpa.dupe(u8, out.written());
    defer gpa.free(b);
    b[5] = 7;
    Reseal.of(b);
    try testing.expectError(error.InvalidThumb, thumbs.parse(b));
    b[5] = 0;
    std.mem.writeInt(u16, b[6..8], 0, .little);
    Reseal.of(b);
    try testing.expectError(error.InvalidThumb, thumbs.parse(b));
    std.mem.writeInt(u16, b[6..8], 2, .little);
    Reseal.of(b);
    try testing.expectError(error.InvalidThumb, thumbs.parse(b));
    std.mem.writeInt(u16, b[6..8], 1, .little);
    // Another version's: made again, never shown.
    for ([_]u8{ thumbs.version - 1, thumbs.version + 1 }) |v| {
        b[4] = v;
        Reseal.of(b);
        try testing.expectError(error.InvalidThumb, thumbs.parse(b));
    }
}

test "thumbnails are made at most `side` on their longer side, keeping the shape" {
    try testing.expectEqual([2]u32{ 384, 288 }, thumbs.fit(5184, 3888));
    try testing.expectEqual([2]u32{ 256, 384 }, thumbs.fit(4000, 6000));
    try testing.expectEqual([2]u32{ 300, 200 }, thumbs.fit(300, 200));
    try testing.expectEqual([2]u32{ 384, 1 }, thumbs.fit(100_000, 10));
    try testing.expectEqual([2]u32{ 1, 1 }, thumbs.fit(0, 0));
}

test "keys: a photo's by its size and first bytes, an edit's by its sidecar" {
    try testing.expect(thumbs.key(10, 20) != thumbs.key(10, 21));
    try testing.expect(thumbs.key(10, 20) != thumbs.key(11, 20));
    try testing.expectEqual(thumbs.key(10, 20), thumbs.key(10, 20));
    try testing.expectEqual(thumbs.none, thumbs.editKey(null));
    try testing.expect(thumbs.editKey(.{ "", "" }) != thumbs.none);
    try testing.expect(thumbs.editKey(.{ "a", "" }) != thumbs.editKey(.{ "b", "" }));
    // Pieces hash as the bytes joined.
    try testing.expectEqual(thumbs.editKey(.{ "ab", "c" }), thumbs.editKey(.{ "a", "bc" }));
    var buf: [2 + 1 + 16 + thumbs.extension.len]u8 = undefined;
    try testing.expectEqualStrings("01/0123456789abcdef.bzt", thumbs.name(&buf, 0x0123456789abcdef));
}

test "the cache folder: XDG_CACHE_HOME when absolute, else HOME's .cache" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings("/x/bayerz", (try thumbs.cacheDir(a, "/x", "/home/me")).?);
    try testing.expectEqualStrings("/home/me/.cache/bayerz", (try thumbs.cacheDir(a, "rel", "/home/me")).?);
    try testing.expectEqual(null, try thumbs.cacheDir(a, null, "rel"));
}

test "saved to and loaded from a folder; a missing or damaged file is none" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;
    const root = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(root);
    const dir = try std.fs.path.join(gpa, &.{ root, "thumbs" });
    defer gpa.free(dir);
    try testing.expectEqual(null, try thumbs.load(gpa, io, dir, 42));
    var px: [4 * 3 * 3]u8 = undefined;
    const t = sample(&px);
    try thumbs.save(gpa, io, dir, 42, t);
    var got = (try thumbs.load(gpa, io, dir, 42)).?;
    defer got.deinit(gpa);
    try testing.expectEqualSlices(u8, t.pixels, got.thumb.pixels);
    try testing.expectEqual(t.edit, got.thumb.edit);
    // Saved again over the old one.
    var t2 = t;
    t2.kind = .render;
    try thumbs.save(gpa, io, dir, 42, t2);
    var got2 = (try thumbs.load(gpa, io, dir, 42)).?;
    defer got2.deinit(gpa);
    try testing.expectEqual(thumbs.Kind.render, got2.thumb.kind);
    var buf: [2 + 1 + 16 + thumbs.extension.len]u8 = undefined;
    const rel = try std.fs.path.join(gpa, &.{ "thumbs", thumbs.name(&buf, 42) });
    defer gpa.free(rel);
    try tmp.dir.writeFile(io, .{ .sub_path = rel, .data = "BZTH damaged" });
    try testing.expectEqual(null, try thumbs.load(gpa, io, dir, 42));
}

fn parseOne(_: std.mem.Allocator, bytes: []const u8) !void {
    _ = try thumbs.parse(bytes);
}

/// The input sealed with a right CRC first, so the fuzzer reaches the checks behind it.
fn parseSealed(a: std.mem.Allocator, bytes: []const u8) !void {
    const copy = try a.alloc(u8, bytes.len + 4);
    defer a.free(copy);
    @memcpy(copy[0..bytes.len], bytes);
    std.mem.writeInt(u32, copy[bytes.len..][0..4], std.hash.Crc32.hash(bytes), .little);
    _ = try thumbs.parse(copy);
}

test "parsing survives every allocation failing" {
    var px: [4 * 3 * 3]u8 = undefined;
    var out = try encoded(sample(&px));
    defer out.deinit();
    try core.testing.expectAllocationFailureSafe(parseSealed, out.written()[0 .. out.written().len - 4]);
    try core.testing.expectAllocationFailureSafe(parseOne, out.written());
}

test "fuzz: thumbnail files" {
    var px: [4 * 3 * 3]u8 = undefined;
    var out = try encoded(sample(&px));
    defer out.deinit();
    const w = out.written();
    try core.testing.fuzzParser(parseSealed, &.{ w[0 .. w.len - 4], "BZTH" });
}
