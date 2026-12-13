//! Tests of `metadata`: the summary read into EXIF fields.

const std = @import("std");
const testing = std.testing;
const core = @import("bz_core");
const metadata = @import("../metadata.zig");

const summary =
    \\{"camera":{"make":"OM Digital Solutions","model":"OM-1","serial_number":"BHX","artist":"Ada"},
    \\"lens":{"model":"M.Zuiko 12-40mm"},
    \\"capture":{"date_time_original":"2024:06:01 09:05:30","exposure_time_s":{"value":0.004,"numerator":1,"denominator":250},
    \\"f_number":{"value":2.8,"numerator":28,"denominator":10},"iso":800,
    \\"exposure_bias_ev":{"value":-0.33,"numerator":-1,"denominator":3},
    \\"focal_length_mm":{"value":25,"numerator":-25,"denominator":1},
    \\"metering_mode":{"code":5,"name":"multi-segment"},"flash":{"code":16,"fired":false,"name":"did not fire"}},
    \\"location":{"latitude":41.2,"longitude":2.5,"latitude_ref":"N","latitude_dms":[{"numerator":41,"denominator":1},{"numerator":11,"denominator":1},{"numerator":2262,"denominator":100}],
    \\"longitude_ref":"E","longitude_dms":[{"numerator":2,"denominator":1},{"numerator":30,"denominator":1},{"numerator":0,"denominator":1}],
    \\"altitude_m":{"numerator":1205,"denominator":10},"below_sea_level":false}}
;

test "the summary's facts, Bayerz as the software, the place only when asked" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const f = (try metadata.fields(a, summary, .{}, true)).?;
    try testing.expectEqualStrings("OM-1", f.model.?);
    try testing.expectEqualStrings("Ada", f.artist.?);
    try testing.expectEqualStrings("Bayerz " ++ core.version, f.software.?);
    try testing.expectEqual(250, f.exposure_time.?.denominator);
    try testing.expectEqual(-1, f.exposure_bias.?.numerator);
    try testing.expectEqual(800, f.iso.?);
    try testing.expectEqual(5, f.metering_mode.?);
    try testing.expectEqual(16, f.flash.?);
    try testing.expectEqual(1, f.color_space.?);
    // A negative focal length is no RATIONAL: left out.
    try testing.expectEqual(null, f.focal_length);
    try testing.expectEqual(null, f.gps);

    const g = (try metadata.fields(a, summary, .{ .gps = true }, false)).?;
    try testing.expectEqual(0xFFFF, g.color_space.?);
    const p = g.gps.?;
    try testing.expectEqual('N', p.latitude_ref);
    try testing.expectEqual(2262, p.latitude[2].numerator);
    try testing.expectEqual(1205, p.altitude.?.numerator);
    try testing.expectEqual(null, p.time);
}

test "each part chosen alone" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const place = (try metadata.fields(a, summary, .{ .shooting = false, .gps = true, .software = false }, true)).?;
    try testing.expectEqual(null, place.model);
    try testing.expectEqual(null, place.software);
    try testing.expectEqual('N', place.gps.?.latitude_ref);
    try testing.expectEqual(1, place.color_space.?);
    const signed = (try metadata.fields(a, summary, .{ .shooting = false }, true)).?;
    try testing.expectEqual(null, signed.iso);
    try testing.expectEqualStrings(metadata.software, signed.software.?);
    const shot = (try metadata.fields(a, summary, .{ .software = false }, true)).?;
    try testing.expectEqual(800, shot.iso.?);
    try testing.expectEqual(null, shot.software);
    try testing.expectEqual(null, try metadata.fields(a, summary, .{ .shooting = false, .software = false }, true));
}

test "no summary, a broken one, or none wanted" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqual(null, try metadata.fields(a, summary, .{ .write = false }, true));
    for ([_]?[]const u8{ null, "not json", "[1,2]", "{\"camera\":3,\"location\":{\"latitude_ref\":\"Q\"}}" }) |s| {
        const f = (try metadata.fields(a, s, .{ .gps = true }, true)).?;
        try testing.expectEqualStrings(metadata.software, f.software.?);
        try testing.expectEqual(null, f.model);
        try testing.expectEqual(null, f.gps);
    }
}

test "a long text is cut on a character's edge" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var json: std.ArrayList(u8) = .empty;
    try json.appendSlice(a, "{\"camera\":{\"model\":\"");
    for (0..200) |_| try json.appendSlice(a, "è"); // 400 bytes
    try json.appendSlice(a, "\"}}");
    const f = (try metadata.fields(a, json.items, .{}, true)).?;
    try testing.expectEqual(254, f.model.?.len);
    try testing.expect(std.unicode.utf8ValidateSlice(f.model.?));
}

fn readAny(gpa: std.mem.Allocator, bytes: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const f = (try metadata.fields(arena.allocator(), bytes, .{ .gps = true }, true)).?;
    // What it gives, the writer takes.
    const codec = @import("bz_codec");
    const s = codec.exif.stream(gpa, &f) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.TestUnexpectedResult,
    };
    gpa.free(s);
}

test "fuzz: any summary gives fields the writer takes" {
    try core.testing.fuzzParser(readAny, &.{ summary, "{}", "{\"location\":{}}" });
}

test "allocation failures are clean" {
    const run = struct {
        fn f(gpa: std.mem.Allocator) !void {
            var arena: std.heap.ArenaAllocator = .init(gpa);
            defer arena.deinit();
            _ = try metadata.fields(arena.allocator(), summary, .{ .gps = true }, true);
        }
    }.f;
    try testing.checkAllAllocationFailures(testing.allocator, run, .{});
}
