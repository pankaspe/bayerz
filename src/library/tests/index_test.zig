const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const Index = @import("../Index.zig");
const testing = std.testing;
const gpa = testing.allocator;

fn sample(a: std.mem.Allocator) !Index {
    var x: Index = try .init(a);
    errdefer x.deinit();
    const data = try x.addPlace("/run/media/me/DATA/fotografia", .{ .uuid = "1b2c-33ff", .inside = "fotografia" });
    const pics = try x.addPlace("/home/me/Immagini", null);
    const om1 = try x.intern("OM Digital Solutions OM-1");
    const lens = try x.intern("M.Zuiko 12-40mm F2.8 PRO");
    _ = try x.put(.{ .place = data, .path = "2025/Alpi/_8310007.ORF", .size = 20_000_000, .mtime = 1_700_000_000_123_456_789, .head = 77, .taken = 1_700_000_000, .camera = om1, .model = try x.intern("OM-1"), .serial = try x.intern("BHX123"), .lens = lens, .iso = 200, .focal = 120, .aperture = 28, .exposure = 1.0 / 250.0, .mode = .{ .stack = .{ .kind = .live_nd, .stops = 6 } } });
    var varies: std.EnumSet(raw.modes.Setting) = .empty;
    varies.insert(.exposure);
    _ = try x.put(.{ .place = data, .path = "2025/Alpi/_8310008.ORF", .size = 20_000_001, .mtime = 5, .head = 78, .camera = om1, .mode = .{ .series = .{ .kind = .bracket, .varies = varies, .shot = 2, .of = 5 } } });
    _ = try x.put(.{ .place = pics, .path = "città/P1000077.RW2", .size = 1, .mtime = -3, .head = 0, .unreadable = true, .sidecar = 99, .rating = Index.rating_rejected, .edited = true });
    return x;
}

fn roundTrip(x: *const Index) !Index {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encode(&out.writer);
    return Index.decode(gpa, out.written());
}

test "an index written and read back is the same" {
    var x = try sample(gpa);
    defer x.deinit();
    var y = try roundTrip(&x);
    defer y.deinit();
    try testing.expectEqual(x.places.items.len, y.places.items.len);
    for (x.places.items, y.places.items) |a, b| {
        try testing.expectEqualStrings(a.root, b.root);
        try testing.expectEqual(a.disk == null, b.disk == null);
        if (a.disk) |d| {
            try testing.expectEqualStrings(d.uuid, b.disk.?.uuid);
            try testing.expectEqualStrings(d.inside, b.disk.?.inside);
        }
    }
    try testing.expectEqual(x.photos.items.len, y.photos.items.len);
    for (x.photos.items, y.photos.items) |a, b| {
        try testing.expectEqualStrings(a.path, b.path);
        try testing.expectEqualStrings(x.string(a.camera), y.string(b.camera));
        try testing.expectEqualStrings(x.string(a.lens), y.string(b.lens));
        try testing.expectEqual(a.size, b.size);
        try testing.expectEqual(a.mtime, b.mtime);
        try testing.expectEqual(a.taken, b.taken);
        try testing.expectEqual(a.exposure, b.exposure);
        try testing.expectEqual(a.unreadable, b.unreadable);
        try testing.expect(std.meta.eql(a.mode, b.mode));
        try testing.expectEqual(a.sidecar, b.sidecar);
        try testing.expectEqual(a.rating, b.rating);
        try testing.expectEqual(a.edited, b.edited);
        try testing.expectEqualStrings(x.string(a.model), y.string(b.model));
    }
    try testing.expectEqual(@as(?u32, 2), y.find(1, "città/P1000077.RW2"));
    try testing.expect(y.photos.items[2].rejected());
    try testing.expectEqual(@as(?u32, null), y.find(0, "città/P1000077.RW2"));
}

test "a photo put again at its path replaces it; places own the folders inside them" {
    var x = try sample(gpa);
    defer x.deinit();
    const n = x.photos.items.len;
    const i = try x.put(.{ .place = 0, .path = "2025/Alpi/_8310008.ORF", .size = 9, .mtime = 9, .head = 9 });
    try testing.expectEqual(@as(u32, 1), i);
    try testing.expectEqual(n, x.photos.items.len);
    try testing.expectEqual(@as(u64, 9), x.photos.items[1].size);
    // A folder inside a place is that place.
    try testing.expectEqual(@as(u16, 0), try x.addPlace("/run/media/me/DATA/fotografia/2025", null));
    try testing.expectEqual(@as(usize, 2), x.places.items.len);
    try testing.expectError(error.InvalidPath, x.addPlace("relative/folder", null));
    try testing.expectError(error.InvalidPath, x.addPlace("/a/../b", null));
    try testing.expectError(error.InvalidPath, x.put(.{ .place = 0, .path = "../escape.orf", .size = 0, .mtime = 0, .head = 0 }));
    try testing.expectError(error.InvalidPath, x.put(.{ .place = 7, .path = "a.orf", .size = 0, .mtime = 0, .head = 0 }));
}

test "a place at the top of a disk holds its folders; Windows paths only on Windows" {
    var x: Index = try .init(gpa);
    defer x.deinit();
    if (core.path.here != .windows) {
        try testing.expectError(error.InvalidPath, x.addPlace("C:/Photos", null));
        return;
    }
    const c = try x.addPlace("C:/", null);
    const n = try x.addPlace("//nas/photos", null);
    try testing.expectEqual(c, try x.addPlace("C:/Photos/2026", null));
    try testing.expectEqualStrings("Photos/2026", x.placeOf("C:/Photos/2026").?.inside);
    try testing.expectError(error.InvalidPath, x.addPlace("D:\\Photos", null));
    _ = try x.put(.{ .place = n, .path = "Alpi/a.orf", .size = 1, .mtime = 1, .head = 1 });
    try testing.expectError(error.InvalidPath, x.put(.{ .place = c, .path = "..\\a.orf", .size = 1, .mtime = 1, .head = 1 }));
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encode(&out.writer);
    var y = try Index.decode(gpa, out.written());
    defer y.deinit();
    try testing.expectEqualStrings("C:/", y.places.items[0].root);
    try testing.expectEqual(@as(?u32, 0), y.find(n, "Alpi/a.orf"));
}

test "taking a place out takes its photos and renumbers the rest" {
    var x = try sample(gpa);
    defer x.deinit();
    x.removePlace(0);
    try testing.expectEqual(@as(usize, 1), x.places.items.len);
    try testing.expectEqual(@as(usize, 1), x.photos.items.len);
    try testing.expectEqual(@as(u16, 0), x.photos.items[0].place);
    try testing.expectEqual(@as(?u32, 0), x.find(0, "città/P1000077.RW2"));
}

test "a moved file keeps its fingerprint" {
    const a: Index.Photo = .{ .place = 0, .path = "a.orf", .size = 10, .mtime = 1, .head = 5, .taken = 100, .serial = 3 };
    var b = a;
    b.place = 1;
    b.path = "elsewhere/a.orf";
    b.mtime = 99;
    try testing.expect(a.sameFile(b));
    b.head = 6;
    try testing.expect(!a.sameFile(b));
    try testing.expectEqual(Index.headHash("abc"), Index.headHash("abc"));
    try testing.expect(Index.headHash("abc") != Index.headHash("abd"));
}

test "a damaged index is refused whole" {
    var x = try sample(gpa);
    defer x.deinit();
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encode(&out.writer);
    const good = out.written();
    // Every byte flipped, every length cut: refused, never read wrong.
    const bad = try gpa.dupe(u8, good);
    defer gpa.free(bad);
    for (0..bad.len) |k| {
        bad[k] ^= 0x41;
        try testing.expectError(error.InvalidIndex, Index.decode(gpa, bad));
        bad[k] ^= 0x41;
    }
    for (0..good.len) |n| try testing.expectError(error.InvalidIndex, Index.decode(gpa, good[0..n]));
    try testing.expectError(error.InvalidIndex, Index.decode(gpa, ""));
}

/// `body` with its CRC: what passes the sum and must still be checked field by field.
fn sealed(a: std.mem.Allocator, body: []const u8) ![]u8 {
    const out = try a.alloc(u8, body.len + 4);
    @memcpy(out[0..body.len], body);
    std.mem.writeInt(u32, out[body.len..][0..4], std.hash.Crc32.hash(body), .little);
    return out;
}

test "an index with a right sum but wrong fields is refused" {
    var x = try sample(gpa);
    defer x.deinit();
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encode(&out.writer);
    const body = try gpa.dupe(u8, out.written()[0 .. out.written().len - 4]);
    defer gpa.free(body);
    // Each byte of the body changed in turn, the sum made right: refused or read; never a crash
    // or a leak.
    var refused: usize = 0;
    for (0..body.len) |k| {
        const was = body[k];
        body[k] = was ^ 0xFF;
        const f = try sealed(gpa, body);
        defer gpa.free(f);
        if (Index.decode(gpa, f)) |y| {
            var z = y;
            z.deinit();
        } else |_| refused += 1;
        body[k] = was;
    }
    try testing.expect(refused > 0);

    // Nested places: refused.
    var n: Index = try .init(gpa);
    defer n.deinit();
    try n.places.append(gpa, .{ .root = "/a" });
    try n.places.append(gpa, .{ .root = "/a/b" });
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    try n.encode(&w.writer);
    try testing.expectError(error.InvalidIndex, Index.decode(gpa, w.written()));
}

test "an index of version 1 is read, its photos to be read again whole" {
    var x = try sample(gpa);
    defer x.deinit();
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encodeAs(&out.writer, 1);
    var y = try Index.decode(gpa, out.written());
    defer y.deinit();
    try testing.expectEqual(x.photos.items.len, y.photos.items.len);
    for (y.photos.items) |p| {
        try testing.expectEqual(Index.sidecar_unread, p.sidecar);
        try testing.expectEqual(Index.stale_mtime, p.mtime);
        try testing.expectEqual(@as(u8, 0), p.rating);
        try testing.expect(!p.edited);
    }
    try testing.expectEqualStrings("2025/Alpi/_8310007.ORF", y.photos.items[0].path);
}

test "an index of version 2 keeps the marks, its photos to be read again" {
    var x = try sample(gpa);
    defer x.deinit();
    try x.setMarks(0, .{ .sidecar = 5, .rating = 4, .edited = true });
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encodeAs(&out.writer, 2);
    var y = try Index.decode(gpa, out.written());
    defer y.deinit();
    for (y.photos.items) |p| try testing.expectEqual(Index.stale_mtime, p.mtime);
    try testing.expectEqual(@as(u8, 4), y.photos.items[0].rating);
    try testing.expect(y.photos.items[0].edited);
}

test "an index of version 4 keeps everything, its photos to be read again for their lenses" {
    var x = try sample(gpa);
    defer x.deinit();
    try x.setMarks(0, .{ .sidecar = 5, .rating = 4, .tags = "alba" });
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encodeAs(&out.writer, 4);
    var y = try Index.decode(gpa, out.written());
    defer y.deinit();
    for (y.photos.items) |p| try testing.expectEqual(Index.stale_mtime, p.mtime);
    try testing.expectEqual(@as(i64, 5), y.photos.items[0].sidecar);
    try testing.expectEqualStrings("alba", y.string(y.photos.items[0].tags));
}

test "a photo's marks set: its stars, rejected or not, the index's generation moved" {
    var x = try sample(gpa);
    defer x.deinit();
    const g = x.generation;
    try x.setMarks(0, .{ .sidecar = 5, .rating = 4, .edited = true });
    try testing.expect(x.generation != g);
    try testing.expectEqual(@as(u8, 4), x.photos.items[0].stars());
    try testing.expect(!x.photos.items[0].rejected());
    const h = x.generation;
    try x.setMarks(0, .{ .sidecar = 5, .rating = 4, .edited = true });
    try testing.expectEqual(h, x.generation);
    try x.setMarks(0, .{ .sidecar = 6, .rating = Index.rating_rejected });
    try testing.expectEqual(@as(u8, 0), x.photos.items[0].stars());
    try testing.expect(x.photos.items[0].rejected());
    try x.setMarks(99, .{}); // past the end: nothing
}

test "marks that do not fit are refused" {
    var x = try sample(gpa);
    defer x.deinit();
    x.photos.items[0].rating = 7;
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encode(&out.writer);
    try testing.expectError(error.InvalidIndex, Index.decode(gpa, out.written()));
    // A rating on a sidecar never looked at.
    x.photos.items[0].rating = 2;
    x.photos.items[0].sidecar = Index.sidecar_unread;
    var out2: std.Io.Writer.Allocating = .init(gpa);
    defer out2.deinit();
    try x.encode(&out2.writer);
    try testing.expectError(error.InvalidIndex, Index.decode(gpa, out2.written()));
}

fn decodeOne(a: std.mem.Allocator, bytes: []const u8) !void {
    var x = try Index.decode(a, bytes);
    x.deinit();
}

fn decodeSealed(a: std.mem.Allocator, bytes: []const u8) !void {
    // The sum made right, so the fuzzer reaches the fields.
    const f = try sealed(a, bytes);
    defer a.free(f);
    try decodeOne(a, f);
}

test "reading an index survives every allocation failing" {
    var x = try sample(gpa);
    defer x.deinit();
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encode(&out.writer);
    try core.testing.expectAllocationFailureSafe(decodeOne, out.written());
}

test "building an index survives every allocation failing" {
    try testing.checkAllAllocationFailures(gpa, struct {
        fn run(a: std.mem.Allocator) !void {
            var x = try sample(a);
            x.deinit();
        }
    }.run, .{});
}

test "fuzz: index file" {
    var x = try sample(gpa);
    defer x.deinit();
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encode(&out.writer);
    const w = out.written();
    try core.testing.fuzzParser(decodeSealed, &.{ w[0 .. w.len - 4], "BZIX" });
}

test "a place given another root keeps its photos; one that is no path is refused" {
    var x: Index = try .init(testing.allocator);
    defer x.deinit();
    const a = try x.addPlace("/data/foto", null);
    _ = try x.put(.{ .place = a, .path = "x/1.ORF", .size = 1, .mtime = 0, .head = 0 });
    try x.setRoot(a, "/data/archivio", .{ .uuid = "ab-cd", .inside = "archivio" });
    try testing.expectEqualStrings("x/1.ORF", x.placeOf("/data/archivio/x/1.ORF").?.inside);
    try testing.expect(x.placeOf("/data/foto/x") == null);
    try testing.expect(x.find(a, "x/1.ORF") != null);
    try testing.expectError(error.InvalidPath, x.setRoot(a, "relative", null));
    try testing.expectError(error.InvalidPath, x.setRoot(9, "/x", null));
}

test "tags: kept, a sidecar of a version without them read again" {
    var x = try sample(gpa);
    defer x.deinit();
    try x.setMarks(0, .{ .sidecar = 5, .rating = 4, .tags = "alba\nMonte Rosa" });
    const g = x.generation;
    try x.setMarks(0, .{ .sidecar = 5, .rating = 4, .tags = "alba\nMonte Rosa" });
    try testing.expectEqual(g, x.generation);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try x.encode(&out.writer);
    var y = try Index.decode(gpa, out.written());
    defer y.deinit();
    try testing.expectEqualStrings("alba\nMonte Rosa", y.string(y.photos.items[0].tags));
    try testing.expectEqual(@as(i64, 5), y.photos.items[0].sidecar);

    var old: std.Io.Writer.Allocating = .init(gpa);
    defer old.deinit();
    try x.encodeAs(&old.writer, 3);
    var z = try Index.decode(gpa, old.written());
    defer z.deinit();
    // Its stars kept until the sidecar is read.
    try testing.expectEqual(Index.sidecar_stale, z.photos.items[0].sidecar);
    try testing.expectEqual(@as(u8, 4), z.photos.items[0].rating);

    // Not a set of tags: refused.
    x.photos.items[0].tags = try x.intern("b\na");
    var bad: std.Io.Writer.Allocating = .init(gpa);
    defer bad.deinit();
    try x.encode(&bad.writer);
    try testing.expectError(error.InvalidIndex, Index.decode(gpa, bad.written()));
}
