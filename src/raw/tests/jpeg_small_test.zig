const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const small = @import("../jpeg_small.zig");
const raw_testing = @import("../testing.zig");

/// Planes of block means as `flatJpeg` takes them, each value from the block's place.
fn planes(gpa: Allocator, o: raw_testing.FlatJpegOptions) ![3][]u8 {
    const one = o.components == 1;
    const h: usize = if (one) 1 else o.h;
    const v: usize = if (one) 1 else o.v;
    const mcux = (@as(usize, o.width) + 8 * h - 1) / (8 * h);
    const mcuy = (@as(usize, o.height) + 8 * v - 1) / (8 * v);
    var out: [3][]u8 = @splat(&.{});
    errdefer for (out) |p| gpa.free(p);
    for (0..o.components) |c| {
        const ch: usize = if (c == 0) h else 1;
        const cv: usize = if (c == 0) v else 1;
        out[c] = try gpa.alloc(u8, mcux * ch * mcuy * cv);
        for (out[c], 0..) |*x, i| x.* = @intCast((i * 37 + c * 91 + 20) % 256);
    }
    return out;
}

fn freePlanes(gpa: Allocator, p: [3][]u8) void {
    for (p) |x| gpa.free(x);
}

fn ycc(y: u8, cb: u8, cr: u8) [3]u8 {
    const fy: f32 = @floatFromInt(y);
    const b: f32 = @as(f32, @floatFromInt(cb)) - 128;
    const r: f32 = @as(f32, @floatFromInt(cr)) - 128;
    const v = [3]f32{ fy + 1.402 * r, fy - 0.344136 * b - 0.714136 * r, fy + 1.772 * b };
    var out: [3]u8 = undefined;
    for (&out, v) |*o, e| o.* = @intFromFloat(std.math.clamp(@round(e), 0, 255));
    return out;
}

test "every block's mean, by sampling, components and restarts" {
    const gpa = testing.allocator;
    const cases = [_]raw_testing.FlatJpegOptions{
        .{ .width = 37, .height = 21 },
        .{ .width = 37, .height = 21, .h = 2, .v = 2, .restart = 3 },
        .{ .width = 40, .height = 33, .h = 2, .v = 1, .restart = 1 },
        .{ .width = 70, .height = 9, .h = 4, .v = 2 },
        .{ .width = 19, .height = 30, .components = 1, .h = 2, .v = 2, .restart = 5 },
        .{ .width = 24, .height = 16, .rgb = true },
    };
    for (cases) |o| {
        const p = try planes(gpa, o);
        defer freePlanes(gpa, p);
        const file = try raw_testing.flatJpeg(gpa, p[0..o.components], o);
        defer gpa.free(file);
        var s = try small.decode(gpa, file);
        defer s.deinit(gpa);
        try testing.expectEqual(@as(u32, (o.width + 7) / 8), s.width);
        try testing.expectEqual(@as(u32, (o.height + 7) / 8), s.height);
        const h: usize = if (o.components == 1) 1 else o.h;
        const v: usize = if (o.components == 1) 1 else o.v;
        const mcux = (@as(usize, o.width) + 8 * h - 1) / (8 * h);
        for (0..s.height) |y| for (0..s.width) |x| {
            const luma = p[0][y * mcux * h + x];
            const want: [3]u8 = if (o.components == 1) @splat(luma) else blk: {
                const ci = (y / v) * mcux + x / h;
                break :blk if (o.rgb) .{ luma, p[1][ci], p[2][ci] } else ycc(luma, p[1][ci], p[2][ci]);
            };
            try testing.expectEqualSlices(u8, &want, s.pixels[(y * s.width + x) * 3 ..][0..3]);
        };
    }
}

test "files not read here are refused" {
    const gpa = testing.allocator;
    const o: raw_testing.FlatJpegOptions = .{ .width = 16, .height = 16, .restart = 1 };
    const p = try planes(gpa, o);
    defer freePlanes(gpa, p);
    const file = try raw_testing.flatJpeg(gpa, p[0..3], o);
    defer gpa.free(file);
    try testing.expectError(error.InvalidData, small.decode(gpa, ""));
    try testing.expectError(error.InvalidData, small.decode(gpa, "\x89PNG\r\n\x1a\n"));
    try testing.expectError(error.InvalidData, small.decode(gpa, file[0 .. file.len / 3]));
    const copy = try gpa.dupe(u8, file);
    defer gpa.free(copy);
    const sof = std.mem.indexOf(u8, copy, &.{ 0xff, 0xc0 }).?;
    // Progressive, then 12-bit, then a width of zero, then a frame too large.
    copy[sof + 1] = 0xc2;
    try testing.expectError(error.Unsupported, small.decode(gpa, copy));
    copy[sof + 1] = 0xc0;
    copy[sof + 4] = 12;
    try testing.expectError(error.Unsupported, small.decode(gpa, copy));
    copy[sof + 4] = 8;
    copy[sof + 7] = 0;
    copy[sof + 8] = 0;
    try testing.expectError(error.InvalidData, small.decode(gpa, copy));
    copy[sof + 5] = 0xff;
    copy[sof + 6] = 0xff;
    copy[sof + 7] = 0xff;
    copy[sof + 8] = 0xff;
    try testing.expectError(error.Unsupported, small.decode(gpa, copy));
    @memcpy(copy, file);
    // A restart marker out of turn.
    const rst = std.mem.indexOf(u8, copy, &.{ 0xff, 0xd0 }).?;
    copy[rst + 1] = 0xd3;
    try testing.expectError(error.InvalidData, small.decode(gpa, copy));
}

test "a damaged scan ends cleanly" {
    const gpa = testing.allocator;
    const o: raw_testing.FlatJpegOptions = .{ .width = 64, .height = 64, .h = 2, .v = 2, .restart = 2 };
    const p = try planes(gpa, o);
    defer freePlanes(gpa, p);
    const file = try raw_testing.flatJpeg(gpa, p[0..3], o);
    defer gpa.free(file);
    const sos = std.mem.indexOf(u8, file, &.{ 0xff, 0xda }).?;
    var prng = std.Random.DefaultPrng.init(7);
    const copy = try gpa.dupe(u8, file);
    defer gpa.free(copy);
    for (0..300) |_| {
        @memcpy(copy, file);
        const at = sos + 14 + prng.random().uintLessThan(usize, file.len - sos - 16);
        copy[at] ^= prng.random().int(u8) | 1;
        if (small.decode(gpa, copy)) |s| {
            var t = s;
            t.deinit(gpa);
        } else |err| switch (err) {
            error.InvalidData, error.Unsupported => {},
            error.OutOfMemory => return err,
        }
    }
}

fn decodeAny(gpa: Allocator, bytes: []const u8) !void {
    var s = try small.decode(gpa, bytes);
    s.deinit(gpa);
}

fn seed(gpa: Allocator, o: raw_testing.FlatJpegOptions) ![]u8 {
    const p = try planes(gpa, o);
    defer freePlanes(gpa, p);
    return raw_testing.flatJpeg(gpa, p[0..o.components], o);
}

test "allocation failures: small JPEG" {
    const gpa = testing.allocator;
    const file = try seed(gpa, .{ .width = 40, .height = 24, .h = 2, .v = 2, .restart = 2 });
    defer gpa.free(file);
    try core.testing.expectAllocationFailureSafe(decodeAny, file);
}

test "fuzz: small JPEG" {
    const gpa = testing.allocator;
    const a = try seed(gpa, .{ .width = 40, .height = 24, .h = 2, .v = 2, .restart = 2 });
    defer gpa.free(a);
    const b = try seed(gpa, .{ .width = 24, .height = 17, .components = 1 });
    defer gpa.free(b);
    try core.testing.fuzzParser(decodeAny, &.{ a, b });
}
