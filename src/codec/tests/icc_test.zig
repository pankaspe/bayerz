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

// --- Lookup-table profiles ------------------------------------------------------------------

const Form = enum { mft1, mft2, mab };

/// A small output profile of tables, `channels` 3 (RGB) or 4 (CMYK), Lab connection, version
/// 2 for lut8/lut16 and 4 for lutAtoB/BtoA. B2A0 on a 2-point grid: device channel k at the
/// corner (i, j, l) is `corner(k, i, j, l)`; A2B0 sends every device colour to mid grey.
fn lutProfile(gpa: std.mem.Allocator, form: Form, channels: u8) ![]u8 {
    var data: std.Io.Writer.Allocating = .init(gpa);
    defer data.deinit();
    const w = &data.writer;
    const base: u32 = 128 + 4 + 12 * 2;
    // B2A0.
    const b2a_at: u32 = base;
    switch (form) {
        .mft1, .mft2 => {
            const wide = form == .mft2;
            try w.writeAll(if (wide) "mft2\x00\x00\x00\x00" else "mft1\x00\x00\x00\x00");
            try w.writeAll(&.{ 3, channels, 2, 0 });
            for (0..3) |r| for (0..3) |c| try w.writeInt(i32, if (r == c) 0x10000 else 0, .big);
            if (wide) {
                try w.writeInt(u16, 2, .big);
                try w.writeInt(u16, 2, .big);
            }
            for (0..3) |_| try curveEntries(w, wide, 256);
            for (0..2) |i| for (0..2) |j| for (0..2) |l| for (0..channels) |k| {
                const v = corner(k, i, j, l);
                if (wide) try w.writeInt(u16, @intFromFloat(@round(v * 65535)), .big) else try w.writeByte(@intFromFloat(@round(v * 255)));
            };
            for (0..channels) |_| try curveEntries(w, wide, 256);
        },
        .mab => {
            try w.writeAll("mBA \x00\x00\x00\x00");
            try w.writeAll(&.{ 3, channels, 0, 0 });
            // B curves, matrix, M curves, grid, A curves: offsets from the element's start.
            const b_off: u32 = 32;
            const matrix_off: u32 = b_off + 3 * 16;
            const m_off: u32 = matrix_off + 48;
            const clut_off: u32 = m_off + 3 * 16;
            const grid_bytes: u32 = 20 + 8 * @as(u32, channels) * 2;
            const a_off: u32 = clut_off + (grid_bytes + 3) / 4 * 4;
            for ([_]u32{ b_off, matrix_off, m_off, clut_off, a_off }) |o| try w.writeInt(u32, o, .big);
            for (0..3) |_| try identityCurve(w);
            // The identity, no offset: the corners stay where they are.
            for (0..3) |r| for (0..3) |c| try w.writeInt(i32, if (r == c) 0x10000 else 0, .big);
            for (0..3) |_| try w.writeInt(i32, 0, .big);
            for (0..3) |_| try identityCurve(w);
            var grid: [16]u8 = @splat(0);
            @memset(grid[0..3], 2);
            try w.writeAll(&grid);
            try w.writeAll(&.{ 2, 0, 0, 0 });
            for (0..2) |i| for (0..2) |j| for (0..2) |l| for (0..channels) |k| {
                try w.writeInt(u16, @intFromFloat(@round(corner(k, i, j, l) * 65535)), .big);
            };
            while (data.written().len % 4 != 0) try w.writeByte(0);
            for (0..channels) |_| try identityCurve(w);
        },
    }
    while (data.written().len % 4 != 0) try w.writeByte(0);
    const b2a_len: u32 = @intCast(data.written().len);
    // A2B0: a grid of 2 points a side, every point mid grey.
    const a2b_at: u32 = base + b2a_len;
    const grey = [3]f64{ 0.5, 128.0 / 255.0, 128.0 / 255.0 };
    const points = std.math.pow(usize, 2, channels);
    switch (form) {
        .mft1, .mft2 => {
            const wide = form == .mft2;
            try w.writeAll(if (wide) "mft2\x00\x00\x00\x00" else "mft1\x00\x00\x00\x00");
            try w.writeAll(&.{ channels, 3, 2, 0 });
            for (0..3) |r| for (0..3) |c| try w.writeInt(i32, if (r == c) 0x10000 else 0, .big);
            if (wide) {
                try w.writeInt(u16, 2, .big);
                try w.writeInt(u16, 2, .big);
            }
            for (0..channels) |_| try curveEntries(w, wide, 256);
            for (0..points) |_| for (grey) |v| {
                if (wide) try w.writeInt(u16, @intFromFloat(@round(v * 65535)), .big) else try w.writeByte(@intFromFloat(@round(v * 255)));
            };
            for (0..3) |_| try curveEntries(w, wide, 256);
        },
        .mab => {
            try w.writeAll("mAB \x00\x00\x00\x00");
            try w.writeAll(&.{ channels, 3, 0, 0 });
            const b_off: u32 = 32;
            const clut_off: u32 = b_off + 3 * 16;
            const grid_bytes: u32 = 20 + @as(u32, @intCast(points)) * 3 * 2;
            const a_off: u32 = clut_off + (grid_bytes + 3) / 4 * 4;
            for ([_]u32{ b_off, 0, 0, clut_off, a_off }) |o| try w.writeInt(u32, o, .big);
            for (0..3) |_| try identityCurve(w);
            var grid: [16]u8 = @splat(0);
            @memset(grid[0..channels], 2);
            try w.writeAll(&grid);
            try w.writeAll(&.{ 2, 0, 0, 0 });
            for (0..points) |_| for (grey) |v| try w.writeInt(u16, @intFromFloat(@round(v * 65535)), .big);
            while (data.written().len % 4 != 0) try w.writeByte(0);
            for (0..channels) |_| try identityCurve(w);
        },
    }
    while (data.written().len % 4 != 0) try w.writeByte(0);
    const a2b_len: u32 = @intCast(data.written().len - b2a_len);

    const total = base + data.written().len;
    const out = try gpa.alloc(u8, total);
    @memset(out[0..base], 0);
    std.mem.writeInt(u32, out[0..4], @intCast(total), .big);
    std.mem.writeInt(u32, out[8..12], if (form == .mab) 0x04400000 else 0x02100000, .big);
    out[12..16].* = "prtr".*;
    out[16..20].* = if (channels == 4) "CMYK".* else "RGB ".*;
    out[20..24].* = "Lab ".*;
    out[36..40].* = "acsp".*;
    std.mem.writeInt(u32, out[128..132], 2, .big);
    for ([_]struct { sig: *const [4]u8, at: u32, len: u32 }{ .{ .sig = "B2A0", .at = b2a_at, .len = b2a_len }, .{ .sig = "A2B0", .at = a2b_at, .len = a2b_len } }, 0..) |e, i| {
        const t = out[132 + 12 * i ..][0..12];
        t[0..4].* = e.sig.*;
        std.mem.writeInt(u32, t[4..8], e.at, .big);
        std.mem.writeInt(u32, t[8..12], e.len, .big);
    }
    @memcpy(out[base..], data.written());
    return out;
}

fn corner(k: usize, i: usize, j: usize, l: usize) f64 {
    const v: f64 = @floatFromInt((k * 5 + i * 3 + j * 2 + l * 7) % 9);
    return v / 8;
}

/// A lut8/lut16 curve of `n` entries (2 for lut16), the identity.
fn curveEntries(w: *std.Io.Writer, wide: bool, n: usize) !void {
    if (wide) {
        try w.writeInt(u16, 0, .big);
        try w.writeInt(u16, 65535, .big);
    } else for (0..n) |i| try w.writeByte(@intCast(i));
}

/// A `para` of type 0, gamma 1: 16 bytes.
fn identityCurve(w: *std.Io.Writer) !void {
    try w.writeAll("para\x00\x00\x00\x00");
    try w.writeInt(u16, 0, .big);
    try w.writeInt(u16, 0, .big);
    try w.writeInt(i32, 0x10000, .big);
}

test "tables of every form read: the grid's corners come back, the way back gives the black" {
    for ([_]Form{ .mft1, .mft2, .mab }) |form| {
        for ([_]u8{ 3, 4 }) |channels| {
            const bytes = try lutProfile(testing.allocator, form, channels);
            defer testing.allocator.free(bytes);
            var d = try icc.readDevice(testing.allocator, bytes);
            defer d.deinit();
            const o = d.output;
            try testing.expectEqual(channels, o.channels);
            try testing.expectEqual(form == .mab, o.perceptual_v4);
            try testing.expectEqual(if (form == .mft2) core.lut.Pcs.lab_legacy else core.lut.Pcs.lab, o.to_pcs);
            const step: f64 = if (form == .mft1) 1.0 / 255.0 else 1.0 / 65535.0;
            for (0..2) |i| for (0..2) |j| for (0..2) |l| {
                const in: core.lut.Values = .{ @floatFromInt(i), @floatFromInt(j), @floatFromInt(l), 0 };
                const v = o.to_device.eval(in);
                for (0..channels) |k| try testing.expectApproxEqAbs(corner(k, i, j, l), v[k], step);
            };
            // Half way along the first axis: the mean of two corners.
            const mid = o.to_device.eval(.{ 0.5, 0, 1, 0 });
            try testing.expectApproxEqAbs((corner(0, 0, 0, 1) + corner(0, 1, 0, 1)) / 2, mid[0], step);
            // Mid grey read back: its light, for version 2; v4 perceptual's reference.
            const grey = core.color.labToXyz(.{ .l = 50, .a = 0, .b = 0 }, profile.pcs_white)[1];
            try testing.expectApproxEqAbs(if (form == .mab) core.lut.perceptual_black[1] else grey, o.blackLight(), 2e-3);
            try testing.expectEqualStrings("ICC profile", d.description);
        }
    }
}

test "tables that do not hold together are refused" {
    const good = try lutProfile(testing.allocator, .mft2, 4);
    defer testing.allocator.free(good);
    var bad = try testing.allocator.dupe(u8, good);
    defer testing.allocator.free(bad);
    // The B2A0's outputs say 3 for a CMYK profile.
    const b2a = std.mem.readInt(u32, good[132 + 4 ..][0..4], .big);
    bad[b2a + 9] = 3;
    try testing.expectError(error.InvalidProfile, icc.readDevice(testing.allocator, bad));
    // A grid of one point.
    @memcpy(bad, good);
    bad[b2a + 10] = 1;
    try testing.expectError(error.InvalidProfile, icc.readDevice(testing.allocator, bad));
    // Curves of more entries than the element holds.
    @memcpy(bad, good);
    std.mem.writeInt(u16, bad[b2a + 48 ..][0..2], 4000, .big);
    try testing.expectError(error.InvalidProfile, icc.readDevice(testing.allocator, bad));
    // No B2A table at all.
    @memcpy(bad, good);
    bad[132..136].* = "XXXX".*;
    try testing.expectError(error.NoOutputTable, icc.readDevice(testing.allocator, bad));
    // Grey.
    @memcpy(bad, good);
    bad[16..20].* = "GRAY".*;
    try testing.expectError(error.UnsupportedSpace, icc.readDevice(testing.allocator, bad));
    // A lutAtoB where a lutBtoA belongs.
    const v4 = try lutProfile(testing.allocator, .mab, 4);
    defer testing.allocator.free(v4);
    var swapped = try testing.allocator.dupe(u8, v4);
    defer testing.allocator.free(swapped);
    const at = std.mem.readInt(u32, v4[132 + 4 ..][0..4], .big);
    swapped[at..][0..4].* = "mAB ".*;
    try testing.expectError(error.InvalidProfile, icc.readDevice(testing.allocator, swapped));
}

fn parseDevice(gpa: std.mem.Allocator, bytes: []const u8) anyerror!void {
    var d = try icc.readDevice(gpa, bytes);
    defer d.deinit();
    _ = d.output.device(.{ 0.4, 0.5, 0.3 });
    _ = d.output.blackLight();
}

test "reading tables survives failed allocations" {
    for ([_]Form{ .mft1, .mft2, .mab }) |form| {
        const bytes = try lutProfile(testing.allocator, form, 4);
        defer testing.allocator.free(bytes);
        try core.testing.expectAllocationFailureSafe(parseDevice, bytes);
    }
}

test "fuzz the table reader" {
    const mft2 = try lutProfile(testing.allocator, .mft2, 4);
    defer testing.allocator.free(mft2);
    const mab = try lutProfile(testing.allocator, .mab, 3);
    defer testing.allocator.free(mab);
    try core.testing.fuzzParser(parseDevice, &.{ mft2, mab });
}

test "the generic press's profile: written the same each time, its tables give the press back" {
    const gpa = testing.allocator;
    var p = try core.press.Press.init(testing.io);
    var t = try core.press.tables(gpa, testing.io, &p);
    defer t.deinit(gpa);
    const own: icc.Printer = .{ .description = "Bayerz test press", .media_white = core.press.paperWhite(), .tables = &t };
    const bytes = try icc.writePrinter(gpa, own);
    defer gpa.free(bytes);
    const again = try icc.writePrinter(gpa, own);
    defer gpa.free(again);
    try testing.expectEqualSlices(u8, bytes, again);
    var id: [16]u8 = undefined;
    var zeroed = try gpa.dupe(u8, bytes);
    defer gpa.free(zeroed);
    @memset(zeroed[84..100], 0);
    std.crypto.hash.Md5.hash(zeroed, &id, .{});
    try testing.expectEqualSlices(u8, &id, bytes[84..100]);

    var d = try icc.readDevice(gpa, bytes);
    defer d.deinit();
    try testing.expectEqual(@as(u8, 4), d.output.channels);
    try testing.expect(d.output.perceptual_v4);
    try testing.expectEqualStrings("Bayerz test press", d.description);
    // Colours the press prints, through the perceptual table (and the v4 black's shift), land
    // where the press puts them.
    var prng = std.Random.DefaultPrng.init(3);
    var worst: f64 = 0;
    for (0..200) |_| {
        const r = prng.random();
        var ink: [4]f64 = .{ r.float(f64) * 0.8, r.float(f64) * 0.8, r.float(f64) * 0.8, r.float(f64) * 0.5 };
        const xyz = p.forward(ink);
        // In the perceptual connection space: the press's black moved to the reference black.
        var pcs: core.color.Xyz = undefined;
        for (&pcs, xyz, p.black, profile.pcs_white, core.lut.perceptual_black) |*o, v, k, wt, b| o.* = b + (v - k) * (wt - b) / (wt - k);
        const dev = d.output.device(pcs);
        ink = .{ dev[0], dev[1], dev[2], dev[3] };
        const got = p.lab(ink);
        const want = core.color.xyzToLab(xyz, profile.pcs_white);
        worst = @max(worst, core.color.deltaE2000(got, want));
    }
    try testing.expect(worst < 1.5);
}
