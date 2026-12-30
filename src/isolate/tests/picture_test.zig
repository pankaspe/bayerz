const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const codec = @import("bz_codec");
const picture = @import("../picture.zig");
const Builtin = core.profile.Builtin;

/// A flat JPEG of `rgb`, 40 × 24, with `segments` (marker and body) put at its start.
fn flat(gpa: Allocator, rgb: [3]u8, segments: []const struct { u8, []const u8 }) ![]u8 {
    var px: [40 * 24 * 3]u8 = undefined;
    for (0..40 * 24) |i| px[i * 3 ..][0..3].* = rgb;
    var file: std.Io.Writer.Allocating = .init(gpa);
    defer file.deinit();
    try codec.jpeg.encode(gpa, testing.io, &file.writer, .{ .width = 40, .height = 24, .channels = .rgb, .samples = .{ .@"8" = &px } }, .{ .quality = 100, .band_pixels = 1024 });
    // The encoder's own profile goes: each test says its own.
    const b = file.written();
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, b[0..2]);
    for (segments) |s| {
        const len: u16 = @intCast(s[1].len + 2);
        try out.appendSlice(gpa, &.{ 0xff, s[0], @intCast(len >> 8), @truncate(len) });
        try out.appendSlice(gpa, s[1]);
    }
    var at: usize = 2;
    while (b[at + 1] != 0xda) {
        const len = std.mem.readInt(u16, b[at + 2 ..][0..2], .big);
        if (b[at + 1] < 0xe0) try out.appendSlice(gpa, b[at..][0 .. 2 + @as(usize, len)]);
        at += 2 + @as(usize, len);
    }
    try out.appendSlice(gpa, b[at..]);
    return out.toOwnedSlice(gpa);
}

/// EXIF: IFD0 with the orientation and the EXIF IFD, that with the colour space.
fn exif(orientation: u8, space: u16) [6 + 8 + 2 + 24 + 4 + 2 + 12 + 4]u8 {
    var b: [62]u8 = @splat(0);
    b[0..16].* = "Exif\x00\x00II*\x00\x08\x00\x00\x00\x02\x00".*;
    b[16..28].* = .{ 0x12, 0x01, 3, 0, 1, 0, 0, 0, orientation, 0, 0, 0 };
    b[28..40].* = .{ 0x69, 0x87, 4, 0, 1, 0, 0, 0, 38, 0, 0, 0 };
    b[44..46].* = .{ 1, 0 };
    b[46..58].* = .{ 0x01, 0xa0, 3, 0, 1, 0, 0, 0, @truncate(space), @intCast(space >> 8), 0, 0 };
    return b;
}

/// `rgb` in `from`, as sRGB, worked out in full precision.
fn expected(from: Builtin, rgb: [3]u8) [3]u8 {
    var l: [3]f64 = undefined;
    for (&l, rgb) |*o, v| o.* = from.curve().decode(@as(f64, @floatFromInt(v)) / 255);
    const m = core.color.rgbToRgb(from.primaries(), .srgb, .bradford).?;
    var out: [3]u8 = undefined;
    const c: core.profile.Curve = .{ .para = Builtin.srgb.curve() };
    for (&out, m.apply(l)) |*o, v| o.* = @intFromFloat(@round(c.encode(v) * 255));
    return out;
}

fn expectColour(p: picture.Picture, want: [3]u8) !void {
    for (want, p.pixels[0..3]) |w, g| if (@max(w, g) - @min(w, g) > 1) {
        std.debug.print("{any}, not {any}\n", .{ p.pixels[0..3], want });
        return error.TestUnexpectedResult;
    };
}

test "colours come out in sRGB, whatever says their space" {
    const gpa = testing.allocator;
    const colour = [3]u8{ 110, 150, 90 };
    const adobe = expected(.adobe_rgb, colour);
    try testing.expect(adobe[0] + 10 < colour[0]);

    const adobe_icc = try codec.icc.write(gpa, .ofBuiltin(.adobe_rgb));
    defer gpa.free(adobe_icc);
    const srgb_icc = try codec.icc.write(gpa, .ofBuiltin(.srgb));
    defer gpa.free(srgb_icc);
    const head = "ICC_PROFILE\x00\x01\x01";
    const as_adobe = try std.mem.concat(gpa, u8, &.{ head, adobe_icc });
    defer gpa.free(as_adobe);
    const as_srgb = try std.mem.concat(gpa, u8, &.{ head, srgb_icc });
    defer gpa.free(as_srgb);
    const camera_adobe = exif(1, 0xffff);
    const camera_srgb = exif(1, 1);

    const Case = struct { segments: []const struct { u8, []const u8 }, want: [3]u8 };
    for ([_]Case{
        .{ .segments = &.{}, .want = colour },
        .{ .segments = &.{.{ 0xe1, &camera_srgb }}, .want = colour },
        // A camera's Adobe RGB: no profile, only the tag.
        .{ .segments = &.{.{ 0xe1, &camera_adobe }}, .want = adobe },
        .{ .segments = &.{.{ 0xe2, as_adobe }}, .want = adobe },
        // The profile counts over the tag.
        .{ .segments = &.{ .{ 0xe1, &camera_adobe }, .{ 0xe2, as_srgb } }, .want = colour },
        .{ .segments = &.{.{ 0xe2, head ++ "not a profile at all" }}, .want = colour },
    }, 0..) |c, i| {
        errdefer std.debug.print("case {d}\n", .{i});
        const file = try flat(gpa, colour, c.segments);
        defer gpa.free(file);
        var p = try picture.read(gpa, file, 0);
        defer p.deinit(gpa);
        try expectColour(p, c.want);
    }
}

test "read small, with the whole size and how it was held" {
    const gpa = testing.allocator;
    const turned = exif(6, 1);
    const file = try flat(gpa, .{ 60, 90, 120 }, &.{.{ 0xe1, &turned }});
    defer gpa.free(file);
    var p = try picture.read(gpa, file, 10);
    defer p.deinit(gpa);
    try testing.expectEqual(10, p.width);
    try testing.expectEqual(6, p.height);
    try testing.expectEqual(40, p.full_width);
    try testing.expectEqual(24, p.full_height);
    try testing.expectEqual(core.Orientation.rotate_90_cw, p.orientation);
    try testing.expectEqual(10 * 6 * 3, p.pixels.len);
    try expectColour(p, .{ 60, 90, 120 });
}

fn readAny(gpa: Allocator, bytes: []const u8) !void {
    var p = try picture.read(gpa, bytes, 16);
    p.deinit(gpa);
}

test "allocation failures: picture with a profile" {
    const gpa = testing.allocator;
    const profile = try codec.icc.write(gpa, .ofBuiltin(.adobe_rgb));
    defer gpa.free(profile);
    const body = try std.mem.concat(gpa, u8, &.{ "ICC_PROFILE\x00\x01\x01", profile });
    defer gpa.free(body);
    const file = try flat(gpa, .{ 1, 2, 3 }, &.{.{ 0xe2, body }});
    defer gpa.free(file);
    try core.testing.expectAllocationFailureSafe(readAny, file);
}

test "a JPEG described from its EXIF, or by its kind alone" {
    const gpa = testing.allocator;
    const Isolation = @import("../Isolation.zig");
    const with = exif(6, 0xffff);
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    for ([_][]const struct { u8, []const u8 }{ &.{.{ 0xe1, &with }}, &.{}, &.{.{ 0xe1, "Exif\x00\x00not a TIFF" }} }, 0..) |segments, i| {
        const bytes = try flat(gpa, .{ 1, 2, 3 }, segments);
        defer gpa.free(bytes);
        try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.jpg", .data = bytes });
        const f = try tmp.dir.openFile(testing.io, "a.jpg", .{});
        defer f.close(testing.io);
        var iso: Isolation = .init(.in_process);
        for ([_]bool{ true, false }) |json| {
            var doc = try iso.describe(gpa, testing.io, f, .{ .json = json }, null);
            defer doc.deinit(gpa);
            try testing.expect(std.mem.indexOf(u8, doc.bytes, "JPEG") != null);
            if (json) {
                const v = try std.json.parseFromSlice(std.json.Value, gpa, doc.bytes, .{});
                defer v.deinit();
                try testing.expectEqualStrings("JPEG", v.value.object.get("format").?.object.get("container").?.string);
                try testing.expectEqual(i == 0, std.mem.indexOf(u8, doc.bytes, "orientation") != null);
            }
        }
    }
    // Cut before it says its size.
    const bytes = try flat(gpa, .{ 1, 2, 3 }, &.{});
    defer gpa.free(bytes);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.jpg", .data = bytes[0..30] });
    const f = try tmp.dir.openFile(testing.io, "a.jpg", .{});
    defer f.close(testing.io);
    var iso: Isolation = .init(.in_process);
    try testing.expectError(error.InvalidData, iso.describe(gpa, testing.io, f, .{}, null));
}

/// A flat 40 × 24 picture of 8 or 16 bits by one of our writers, in Adobe RGB.
fn written(gpa: Allocator, comptime encoder: type, comptime T: type, rgb: [3]T) ![]u8 {
    const icc = try codec.icc.write(gpa, .ofBuiltin(.adobe_rgb));
    defer gpa.free(icc);
    var px: [40 * 24 * 3]T = undefined;
    for (0..40 * 24) |i| px[i * 3 ..][0..3].* = rgb;
    var file: std.Io.Writer.Allocating = .init(gpa);
    defer file.deinit();
    try encoder.encode(gpa, testing.io, &file.writer, .{ .width = 40, .height = 24, .channels = .rgb, .samples = if (T == u8) .{ .@"8" = &px } else .{ .@"16" = &px } }, .{ .color = .{ .icc = .{ .data = icc } } });
    return file.toOwnedSlice();
}

test "PNG, WebP and TIFF in sRGB too, 8 and 16 bits" {
    const gpa = testing.allocator;
    const colour = [3]u8{ 110, 150, 90 };
    const want = expected(.adobe_rgb, colour);
    const deep = [3]u16{ 110 * 257, 150 * 257, 90 * 257 };
    const files = [_][]u8{
        try written(gpa, codec.png, u8, colour),
        try written(gpa, codec.webp, u8, colour),
        try written(gpa, codec.tiff, u8, colour),
        try written(gpa, codec.png, u16, deep),
        try written(gpa, codec.tiff, u16, deep),
    };
    defer for (files) |f| gpa.free(f);
    for (files, [_]picture.Kind{ .png, .webp, .tiff, .png, .tiff }, 0..) |f, kind, i| {
        errdefer std.debug.print("file {d}\n", .{i});
        try testing.expectEqual(kind, picture.Kind.of(f[0..picture.head_len]).?);
        var p = try picture.read(gpa, f, 10);
        defer p.deinit(gpa);
        try testing.expectEqual(10, p.width);
        try testing.expectEqual(40, p.full_width);
        try expectColour(p, want);
    }
}

test "deep colours: the darks of a linear space keep their steps" {
    const gpa = testing.allocator;
    var linear = Builtin.srgb.rgb();
    linear.curves = @splat(.{ .para = .{ .g = 1 } });
    const srgb: core.profile.Curve = .{ .para = Builtin.srgb.curve() };
    for (0..256) |v| {
        const light: u16 = @intFromFloat(@round(srgb.decode(@as(f64, @floatFromInt(v)) / 255) * 65535));
        const out = try picture.deepToSrgb(gpa, &.{ light, light, light }, linear);
        defer gpa.free(out);
        try testing.expect(@abs(@as(i32, out[1]) - @as(i32, @intCast(v))) <= 1);
    }
}

test "an EXIF block is found among the pieces of a PNG and a WebP" {
    const gpa = testing.allocator;
    const block = exif(6, 1);
    inline for (.{ codec.png, codec.webp }, .{ picture.Kind.png, picture.Kind.webp }) |encoder, kind| {
        const plain = try written(gpa, encoder, u8, .{ 1, 2, 3 });
        defer gpa.free(plain);
        try testing.expectEqual(null, picture.exifIn(.init(plain), kind));
        // Before the end mark of the PNG, at the end of the WebP; with the mark a JPEG has or without.
        for ([_]usize{ 0, 6 }) |from| {
            const body = block[from..];
            var len: [4]u8 = undefined;
            std.mem.writeInt(u32, &len, @intCast(body.len), if (kind == .png) .big else .little);
            const at = if (kind == .png) plain.len - 12 else plain.len;
            const file = if (kind == .png)
                try std.mem.concat(gpa, u8, &.{ plain[0..at], &len, "eXIf", body, "\x00\x00\x00\x00", plain[at..] })
            else
                try std.mem.concat(gpa, u8, &.{ plain, "EXIF", &len, body });
            defer gpa.free(file);
            try testing.expectEqualSlices(u8, block[6..], picture.exifIn(.init(file), kind).?);
            var p = try picture.read(gpa, file, 0);
            defer p.deinit(gpa);
            try testing.expectEqual(core.Orientation.rotate_90_cw, p.orientation);
            // Described from it, by the format's name.
            var tmp = testing.tmpDir(.{});
            defer tmp.cleanup();
            try tmp.dir.writeFile(testing.io, .{ .sub_path = "a", .data = file });
            const f = try tmp.dir.openFile(testing.io, "a", .{});
            defer f.close(testing.io);
            var iso: @import("../Isolation.zig") = .init(.in_process);
            var doc = try iso.describe(gpa, testing.io, f, .{ .json = true }, null);
            defer doc.deinit(gpa);
            try testing.expect(std.mem.indexOf(u8, doc.bytes, "\"" ++ comptime kind.name() ++ "\"") != null);
            try testing.expect(std.mem.indexOf(u8, doc.bytes, "orientation") != null);
        }
    }
}

test "a JPEG of a kind not read is not called damaged when described" {
    const gpa = testing.allocator;
    const bytes = try flat(gpa, .{ 1, 2, 3 }, &.{});
    defer gpa.free(bytes);
    bytes[std.mem.indexOf(u8, bytes, &.{ 0xff, 0xc0 }).? + 1] = 0xc9;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.jpg", .data = bytes });
    const f = try tmp.dir.openFile(testing.io, "a.jpg", .{});
    defer f.close(testing.io);
    var iso: @import("../Isolation.zig") = .init(.in_process);
    try testing.expectError(error.Unsupported, iso.describe(gpa, testing.io, f, .{}, null));
}

fn readSmall(gpa: Allocator, bytes: []const u8) !void {
    // Sizes that take a while to fill are for the other tests.
    if (picture.Kind.of(bytes) == .jpeg) {
        const said = try @import("bz_raw").jpeg.info(bytes);
        if (@as(u64, said.width) * said.height > 1 << 18) return error.Unsupported;
    } else if (picture.Kind.of(bytes) != .png or bytes.len < 24 or
        @as(u64, std.mem.readInt(u32, bytes[16..20], .big)) * std.mem.readInt(u32, bytes[20..24], .big) > 1 << 18) return error.Unsupported;
    return readAny(gpa, bytes);
}

test "fuzz: a picture with its EXIF and profile" {
    const gpa = testing.allocator;
    const profile = try codec.icc.write(gpa, .ofBuiltin(.adobe_rgb));
    defer gpa.free(profile);
    const body = try std.mem.concat(gpa, u8, &.{ "ICC_PROFILE\x00\x01\x01", profile });
    defer gpa.free(body);
    const turned = exif(6, 0xffff);
    const jpeg = try flat(gpa, .{ 1, 2, 3 }, &.{ .{ 0xe1, &turned }, .{ 0xe2, body } });
    defer gpa.free(jpeg);
    const png = try written(gpa, codec.png, u16, .{ 1, 2, 3 });
    defer gpa.free(png);
    try core.testing.fuzzParserUpTo(2048, readSmall, &.{ jpeg, png });
}
