//! Tests of `identify`: a camera named in each container, broken ones, fuzz.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const ByteSource = @import("../ByteSource.zig");
const Tiff = @import("../Tiff.zig");
const identify = @import("../identify.zig");
const TiffBuilder = @import("../testing.zig").TiffBuilder;
const Allocator = std.mem.Allocator;

/// A TIFF naming the camera in its first IFD.
fn cameraTiff(gpa: Allocator, make: []const u8, model: []const u8) ![]u8 {
    var b: TiffBuilder = try .init(gpa, .little, false);
    errdefer b.deinit();
    const ifd = try b.ifd(&.{
        .{ .tag = Tiff.tag.make, .value = .{ .ascii = make } },
        .{ .tag = Tiff.tag.model, .value = .{ .ascii = model } },
    });
    b.setFirstIfd(ifd);
    return b.finish();
}

fn boxOf(a: Allocator, kind: []const u8, content: []const u8) ![]u8 {
    const out = try std.mem.concat(a, u8, &.{ "\x00\x00\x00\x00", kind, content });
    std.mem.writeInt(u32, out[0..4], @intCast(out.len), .big);
    return out;
}

const uuid = "uuid\x85\xc0\xb6\x87\x82\x0f\x11\xe0\x81\x11\xf4\xce\x46\x2b\x6a\x48";

fn cr3(a: Allocator, tiff: []const u8) ![]u8 {
    const own = try boxOf(a, uuid, try std.mem.concat(a, u8, &.{ try boxOf(a, "CNCV", "CanonCR3"), try boxOf(a, "CMT1", tiff) }));
    const other = try boxOf(a, "uuid0123456789abcdef", "x");
    const moov = try boxOf(a, "moov", try std.mem.concat(a, u8, &.{ other, own }));
    return std.mem.concat(a, u8, &.{ try boxOf(a, "ftyp", "crx \x00\x00\x00\x01"), moov });
}

fn mrw(a: Allocator, tiff: []const u8) ![]u8 {
    var size: [4]u8 = undefined;
    std.mem.writeInt(u32, &size, @intCast(tiff.len), .big);
    return std.mem.concat(a, u8, &.{ "\x00MRM\x00\x00\x00\x00", "\x00PRD\x00\x00\x00\x02ab", "\x00TTW", &size, tiff });
}

const zeros: [28]u8 = @splat(0);
const raf = "FUJIFILMCCD-RAW 0201FF383501X-T5" ++ zeros;

test "the camera of each container" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const f = identify.identify(.init(raf)).?;
    try testing.expectEqual(.raf, f.format);
    try testing.expectEqualStrings("FUJIFILM", f.make.?);
    try testing.expectEqualStrings("X-T5", f.model.?);

    const tiff = try cameraTiff(a, "Canon", "Canon EOS R5");
    const c = identify.identify(.init(try cr3(a, tiff))).?;
    try testing.expectEqual(.cr3, c.format);
    try testing.expectEqualStrings("Canon EOS R5", c.model.?);
    const m = identify.identify(.init(try mrw(a, tiff))).?;
    try testing.expectEqual(.mrw, m.format);
    try testing.expectEqualStrings("Canon", m.make.?);
    try testing.expectEqual(.x3f, identify.identify(.init("FOVb\x00\x00\x02\x00")).?.format);
}

test "a broken file keeps its format; another is none" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqual(null, identify.identify(.init(raf[0..28])).?.model);
    const whole = try cr3(a, try cameraTiff(a, "Canon", "Canon EOS R5"));
    // Every cut: never a crash, always a CR3 once its brand is there.
    for (12..whole.len) |n| try testing.expectEqual(.cr3, identify.identify(.init(whole[0..n])).?.format);
    // Sizes: none, 64-bit past the end, less than a header.
    for ([_][]const u8{ "\x00\x00\x00\x00", "\x00\x00\x00\x01", "\x00\x00\x00\x07", "\xff\xff\xff\xff" }) |size| {
        const b = try a.dupe(u8, whole);
        @memcpy(b[16..20], size);
        try testing.expectEqual(.cr3, identify.identify(.init(b)).?.format);
    }
    try testing.expectEqual(null, identify.identify(.init("\x00\x00\x00\x18ftypheic")));
    try testing.expectEqual(null, identify.identify(.init("II*\x00\x08\x00\x00\x00")));
    try testing.expectEqual(null, identify.identify(.init("")));
}

test "the maker said once" {
    const cases = [_]struct { ?[]const u8, ?[]const u8, []const u8 }{
        .{ "Canon", "Canon EOS R5", "Canon EOS R5" },
        .{ "NIKON CORPORATION", "NIKON Z 6", "NIKON Z 6" },
        .{ "SONY", "ILCE-7M4", "SONY ILCE-7M4" },
        .{ "Leica Camera AG", "LEICA", "LEICA" },
        .{ "OM Digital Solutions", "OM-1", "OM Digital Solutions OM-1" },
        .{ null, "X", "X" },
        .{ "X", null, "X" },
        .{ null, null, "" },
    };
    for (cases) |c| {
        var buf: [64]u8 = undefined;
        var w: std.Io.Writer = .fixed(&buf);
        try identify.writeCamera(&w, c[0], c[1]);
        try testing.expectEqualStrings(c[2], w.buffered());
    }
}

fn exercise(_: Allocator, bytes: []const u8) !void {
    const i = identify.identify(.init(bytes)) orelse return;
    for ([_]?[]const u8{ i.make, i.model }) |t| if (t) |x| for (x) |b| std.mem.doNotOptimizeAway(b);
}

test "fuzz: any bytes" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const tiff = try cameraTiff(a, "Canon", "Canon EOS R5");
    try core.testing.fuzzParser(exercise, &.{ raf, try cr3(a, tiff), try mrw(a, tiff) });
}
