const std = @import("std");
const core = @import("bz_core");
const raw = @import("bz_raw");
const library = @import("bz_library");
const PairTimes = @import("../PairTimes.zig");
const testing = std.testing;
const gpa = testing.allocator;
const io = testing.io;

fn settle(pt: *PairTimes) !bool {
    var grew = false;
    for (0..4000) |_| {
        if (try pt.step()) grew = true;
        if (!pt.busy()) return grew or try pt.step();
        try std.Io.sleep(io, .fromMilliseconds(2), .awake);
    }
    return error.NeverSettled;
}

/// A JPEG taken at `when` (EXIF's text); null: one that does not say.
fn jpeg(when: ?[]const u8) ![]u8 {
    const plane: [1]u8 = .{128};
    const plain = try raw.testing.flatJpeg(gpa, &.{&plane}, .{ .width = 8, .height = 8, .components = 1 });
    const text = when orelse return plain;
    defer gpa.free(plain);
    const taken = try std.mem.concat(gpa, u8, &.{ text, "\x00" });
    defer gpa.free(taken);
    var b: raw.testing.TiffBuilder = try .init(gpa, .little, false);
    defer b.deinit();
    const exif = try b.ifd(&.{.{ .tag = 0x9003, .value = .{ .ascii = taken } }});
    b.setFirstIfd(try b.ifd(&.{.{ .tag = 0x8769, .value = .{ .longs = &.{@intCast(exif)} } }}));
    const tiff = try b.finish();
    defer gpa.free(tiff);
    var len: [2]u8 = undefined;
    std.mem.writeInt(u16, &len, @intCast(tiff.len + 8), .big);
    return std.mem.concat(gpa, u8, &.{ plain[0..2], "\xff\xe1", &len, "Exif\x00\x00", tiff, plain[2..] });
}

const shot = "2026:08:31 16:34:10";
const other = "2025:01:02 03:04:05";

const Times = struct {
    pt: *const PairTimes,
    pub fn taken(t: Times, path: []const u8) ?i64 {
        return t.pt.takenNow(path);
    }
};

test "a RAW takes along only the JPEG of its own shot, once both were read" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try core.path.realIn(tmp.dir, io, ".", a);
    const orf = try raw.testing.orfWith(gpa, 5220, 3912, .{ .taken = shot });
    defer gpa.free(orf);
    // 1: the camera's pair; 2: a JPEG of another day; 3: one that does not say; 4: damaged.
    const dates = [_]?[]const u8{ shot, other, null };
    var paths: std.ArrayList([]const u8) = .empty;
    for (1..5) |n| {
        const r = try std.fmt.allocPrint(a, "{d}.ORF", .{n});
        const j = try std.fmt.allocPrint(a, "{d}.JPG", .{n});
        try tmp.dir.writeFile(io, .{ .sub_path = r, .data = orf });
        const bytes = if (n < 4) try jpeg(dates[n - 1]) else try gpa.dupe(u8, "not a picture");
        defer gpa.free(bytes);
        try tmp.dir.writeFile(io, .{ .sub_path = j, .data = bytes });
        try paths.append(a, try core.path.join(a, &.{ root, r }));
        try paths.append(a, try core.path.join(a, &.{ root, j }));
    }
    const raws = [_][]const u8{ paths.items[0], paths.items[2], paths.items[4], paths.items[6] };

    var pt: PairTimes = .init(gpa, io);
    defer pt.deinit();
    try pt.start(.in_process);
    defer pt.stop();
    // Nothing read yet: every RAW alone.
    for (try library.pairs.onDisk(a, io, &raws, Times{ .pt = &pt })) |j| try testing.expect(j == null);
    try pt.ask(paths.items);
    try testing.expect(try settle(&pt));
    try testing.expectEqual(@as(u32, 1), pt.generation);
    const got = try library.pairs.onDisk(a, io, &raws, Times{ .pt = &pt });
    try testing.expectEqualStrings("1.JPG", got[0].?);
    for (got[1..]) |j| try testing.expect(j == null);

    // Asked again, nothing changed: nothing new.
    try pt.ask(paths.items);
    try testing.expect(!try settle(&pt));
    try testing.expectEqual(@as(u32, 1), pt.generation);

    // Another JPEG put in its place: not the one read, so it stays.
    const strange = try jpeg(null);
    defer gpa.free(strange);
    try tmp.dir.writeFile(io, .{ .sub_path = "1.JPG", .data = strange });
    try testing.expect((try library.pairs.onDisk(a, io, raws[0..1], Times{ .pt = &pt }))[0] == null);
    try testing.expect(pt.taken(paths.items[1]) != null);
    // Gone: forgotten at the next look.
    try tmp.dir.deleteFile(io, "1.JPG");
    try pt.ask(paths.items[0..2]);
    try testing.expect(try settle(&pt));
    try testing.expect(pt.taken(paths.items[1]) == null);
}
