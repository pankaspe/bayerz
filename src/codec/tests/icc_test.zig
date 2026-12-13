const std = @import("std");
const core = @import("bz_core");
const icc = @import("../icc.zig");
const Color = @import("../color.zig").Color;
const profile = core.profile;
const testing = std.testing;

test "every built-in profile reads back as written, with its MD5 ID" {
    for (std.enums.values(profile.Builtin)) |b| {
        const own: icc.Own = .ofBuiltin(b);
        const bytes = try icc.write(testing.allocator, own);
        defer testing.allocator.free(bytes);
        try testing.expectEqual(bytes.len, std.mem.readInt(u32, bytes[0..4], .big));
        try (Color{ .icc = .{ .data = bytes, .description = b.title() } }).validate();
        // The ID is the MD5 of the profile with it (and flags, intent) zero.
        var copy = try testing.allocator.dupe(u8, bytes);
        defer testing.allocator.free(copy);
        @memset(copy[84..100], 0);
        var id: [16]u8 = undefined;
        std.crypto.hash.Md5.hash(copy, &id, .{});
        try testing.expectEqualSlices(u8, &id, bytes[84..100]);

        var r = try icc.read(testing.allocator, bytes);
        defer r.deinit(testing.allocator);
        try testing.expectEqualStrings(b.title(), r.description);
        try testing.expect(r.rgb.colorants.approxEqual(own.rgb.colorants, 0));
        for (r.rgb.curves) |c| try testing.expectEqual(own.rgb.curves[0].para, c.para);
        // The same space twice gives the same bytes.
        const again = try icc.write(testing.allocator, own);
        defer testing.allocator.free(again);
        try testing.expectEqualSlices(u8, bytes, again);
    }
}

/// A version 2 profile as many in the wild are: a `desc` text, `curv` tables and gammas.
fn v2Profile(gpa: std.mem.Allocator, space: *const [4]u8, with_matrix: bool, with_lut: bool) ![]u8 {
    var data: std.Io.Writer.Allocating = .init(gpa);
    defer data.deinit();
    const w = &data.writer;
    const Entry = struct { sig: *const [4]u8, at: u32, len: u32 };
    var entries: [12]Entry = undefined;
    var n: usize = 0;
    const count: u32 = @as(u32, if (with_matrix) 7 else 1) + @as(u32, @intFromBool(with_lut));
    const base: u32 = 128 + 4 + 12 * count;
    const add = struct {
        fn f(e: []Entry, k: *usize, d: *std.Io.Writer.Allocating, sig: *const [4]u8, at: u32, b: u32) !void {
            e[k.*] = .{ .sig = sig, .at = b + at, .len = @intCast(d.written().len - at) };
            k.* += 1;
            while (d.written().len % 4 != 0) try d.writer.writeByte(0);
        }
    }.f;
    var at: u32 = @intCast(data.written().len);
    try w.writeAll("desc\x00\x00\x00\x00");
    const text = "sRGB  IEC61966-2.1 \x01";
    try w.writeInt(u32, text.len + 1, .big);
    try w.writeAll(text ++ "\x00");
    try add(&entries, &n, &data, "desc", at, base);
    if (with_matrix) {
        const cols = [3][3]f64{ .{ 0.4361, 0.2225, 0.0139 }, .{ 0.3851, 0.7169, 0.0971 }, .{ 0.1431, 0.0606, 0.7141 } };
        for ([_]*const [4]u8{ "rXYZ", "gXYZ", "bXYZ" }, cols) |sig, col| {
            at = @intCast(data.written().len);
            try w.writeAll("XYZ \x00\x00\x00\x00");
            for (col) |v| try w.writeInt(i32, @intFromFloat(@round(v * 65536)), .big);
            try add(&entries, &n, &data, sig, at, base);
        }
        // Red: a table of the sRGB curve; green: a gamma; blue: a para type 1.
        at = @intCast(data.written().len);
        try w.writeAll("curv\x00\x00\x00\x00");
        try w.writeInt(u32, 1024, .big);
        for (0..1024) |i| {
            const x = @as(f64, @floatFromInt(i)) / 1023;
            const y = profile.Builtin.srgb.curve().decode(x);
            try w.writeInt(u16, @intFromFloat(@round(y * 65535)), .big);
        }
        try add(&entries, &n, &data, "rTRC", at, base);
        at = @intCast(data.written().len);
        try w.writeAll("curv\x00\x00\x00\x00");
        try w.writeInt(u32, 1, .big);
        try w.writeInt(u16, 0x0233, .big);
        try add(&entries, &n, &data, "gTRC", at, base);
        at = @intCast(data.written().len);
        try w.writeAll("para\x00\x00\x00\x00");
        try w.writeInt(u16, 1, .big);
        try w.writeInt(u16, 0, .big);
        for ([_]f64{ 2.2, 1, 0 }) |v| try w.writeInt(i32, @intFromFloat(@round(v * 65536)), .big);
        try add(&entries, &n, &data, "bTRC", at, base);
    }
    if (with_lut) {
        at = @intCast(data.written().len);
        try w.writeAll("mft2\x00\x00\x00\x00");
        try add(&entries, &n, &data, "A2B0", at, base);
    }
    std.debug.assert(n == count);
    const total = base + data.written().len;
    const out = try gpa.alloc(u8, total);
    @memset(out[0..base], 0);
    std.mem.writeInt(u32, out[0..4], @intCast(total), .big);
    std.mem.writeInt(u32, out[8..12], 0x02100000, .big);
    out[12..16].* = "mntr".*;
    out[16..20].* = space.*;
    out[20..24].* = "XYZ ".*;
    out[36..40].* = "acsp".*;
    std.mem.writeInt(u32, out[128..132], count, .big);
    for (entries[0..n], 0..) |e, i| {
        const t = out[132 + 12 * i ..][0..12];
        t[0..4].* = e.sig.*;
        std.mem.writeInt(u32, t[4..8], e.at, .big);
        std.mem.writeInt(u32, t[8..12], e.len, .big);
    }
    @memcpy(out[base..], data.written());
    return out;
}

test "a version 2 profile: tables, gammas, type 1, its description made plain" {
    const bytes = try v2Profile(testing.allocator, "RGB ", true, false);
    defer testing.allocator.free(bytes);
    var r = try icc.read(testing.allocator, bytes);
    defer r.deinit(testing.allocator);
    try testing.expectEqualStrings("sRGB IEC61966-2.1", r.description);
    try testing.expectEqual(@as(usize, 1024), r.rgb.curves[0].table.len);
    try testing.expectApproxEqAbs(@as(f64, 0.2140), r.rgb.curves[0].decode(0.5), 2e-4);
    try testing.expectApproxEqAbs(@as(f64, 563.0 / 256.0), r.rgb.curves[1].para.g, 1e-3);
    try testing.expectApproxEqAbs(std.math.pow(f64, 0.5, 2.2), r.rgb.curves[2].decode(0.5), 1e-4);
    try testing.expect(r.rgb.toDevice() != null);
    try (Color{ .icc = .{ .data = bytes, .description = r.description } }).validate();
}

test "profiles that cannot be written in are refused with their reason" {
    const cmyk = try v2Profile(testing.allocator, "CMYK", true, false);
    defer testing.allocator.free(cmyk);
    try testing.expectError(error.NotRgb, icc.read(testing.allocator, cmyk));
    const lut = try v2Profile(testing.allocator, "RGB ", false, true);
    defer testing.allocator.free(lut);
    try testing.expectError(error.LutOnly, icc.read(testing.allocator, lut));
    const none = try v2Profile(testing.allocator, "RGB ", false, false);
    defer testing.allocator.free(none);
    try testing.expectError(error.InvalidProfile, icc.read(testing.allocator, none));

    const good = try icc.write(testing.allocator, .ofBuiltin(.srgb));
    defer testing.allocator.free(good);
    var bad = try testing.allocator.dupe(u8, good);
    defer testing.allocator.free(bad);
    bad[12..16].* = "scnr".*;
    try testing.expectError(error.NotOutput, icc.read(testing.allocator, bad));
    @memcpy(bad, good);
    bad[36] = 'x';
    try testing.expectError(error.InvalidProfile, icc.read(testing.allocator, bad));
    // Shorter than it says.
    try testing.expectError(error.InvalidProfile, icc.read(testing.allocator, good[0 .. good.len - 1]));
    try testing.expectError(error.InvalidProfile, icc.read(testing.allocator, good[0..100]));
    // A tag past the end.
    @memcpy(bad, good);
    std.mem.writeInt(u32, bad[132 + 4 ..][0..4], @intCast(good.len - 4), .big);
    try testing.expectError(error.InvalidProfile, icc.read(testing.allocator, bad));
}

fn parse(gpa: std.mem.Allocator, bytes: []const u8) anyerror!void {
    var r = try icc.read(gpa, bytes);
    defer r.deinit(gpa);
    _ = r.rgb.toDevice();
    for (r.rgb.curves) |c| _ = c.encode(0.5);
}

test "reading survives failed allocations" {
    const v2 = try v2Profile(testing.allocator, "RGB ", true, false);
    defer testing.allocator.free(v2);
    try core.testing.expectAllocationFailureSafe(parse, v2);
    const own = try icc.write(testing.allocator, .ofBuiltin(.prophoto));
    defer testing.allocator.free(own);
    try core.testing.expectAllocationFailureSafe(parse, own);
}

test "fuzz the profile reader" {
    const own = try icc.write(testing.allocator, .ofBuiltin(.display_p3));
    defer testing.allocator.free(own);
    const lut = try v2Profile(testing.allocator, "RGB ", false, true);
    defer testing.allocator.free(lut);
    try core.testing.fuzzParser(parse, &.{ own, lut });
}
