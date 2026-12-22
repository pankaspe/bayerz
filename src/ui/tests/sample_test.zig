const std = @import("std");
const testing = std.testing;
const sample = @import("../sample.zig");
const Sample = sample.Sample;

fn count(pixels: []const u32, color: u32) usize {
    return std.mem.countScalar(u32, pixels, color);
}

test "the sample photo is read whole, a sun and rocks clipped in it" {
    var s = try Sample.init(testing.allocator);
    defer s.deinit(testing.allocator);
    try testing.expectEqual(480, s.width);
    try testing.expectEqual(360, s.height);
    // The first and last pixels as ImageMagick reads them.
    try testing.expectEqual(0xff374a65, s.pixels[0]);
    try testing.expectEqual(0xff0b0c1a, s.pixels[s.pixels.len - 1]);
    var high: usize = 0;
    var low: usize = 0;
    for (s.pixels) |p| {
        const c = sample.clipped(p);
        high += @intFromBool(c.highlight);
        low += @intFromBool(c.shadow);
    }
    try testing.expect(high > s.pixels.len / 200 and high < s.pixels.len / 20);
    try testing.expect(low > s.pixels.len / 20 and low < s.pixels.len / 5);
}

test "drawn at another size it keeps its marks; stripes cover half of what colour does" {
    var s = try Sample.init(testing.allocator);
    defer s.deinit(testing.allocator);
    const w = 333;
    const h = 250;
    const colour = try testing.allocator.alloc(u32, w * h);
    defer testing.allocator.free(colour);
    const striped = try testing.allocator.alloc(u32, w * h);
    defer testing.allocator.free(striped);
    s.draw(w, h, false, colour);
    s.draw(w, h, true, striped);
    for ([_]u32{ 0xffff3030, 0xff3070ff }) |mark| {
        const whole = count(colour, mark);
        const part = count(striped, mark);
        try testing.expect(whole > 100);
        try testing.expect(part * 10 > whole * 3 and part * 10 < whole * 7);
    }
    // A single pixel, and none.
    s.draw(1, 1, false, colour[0..1]);
    s.draw(0, 0, false, colour[0..0]);
}

test "memory running out while the sample is read leaks nothing" {
    try testing.checkAllAllocationFailures(testing.allocator, struct {
        fn run(gpa: std.mem.Allocator) !void {
            var s = try Sample.init(gpa);
            s.deinit(gpa);
        }
    }.run, .{});
}
