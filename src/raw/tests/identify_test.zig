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

    const tiff = try cameraTiff(a, "Minolta Co., Ltd.", "DiMAGE 7");
    const m = identify.identify(.init(try mrw(a, tiff))).?;
    try testing.expectEqual(.mrw, m.format);
    try testing.expectEqualStrings("DiMAGE 7", m.model.?);
    try testing.expectEqual(.x3f, identify.identify(.init("FOVb\x00\x00\x02\x00")).?.format);
}

test "a broken file keeps its format; another is none" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqual(null, identify.identify(.init(raf[0..28])).?.model);
    // Every cut: never a crash, always an MRW once its mark is there.
    const whole = try mrw(a, try cameraTiff(a, "Minolta Co., Ltd.", "DiMAGE 7"));
    for (8..whole.len) |n| try testing.expectEqual(.mrw, identify.identify(.init(whole[0..n])).?.format);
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
    const tiff = try cameraTiff(a, "Minolta Co., Ltd.", "DiMAGE 7");
    try core.testing.fuzzParser(exercise, &.{ raf, try mrw(a, tiff) });
}
