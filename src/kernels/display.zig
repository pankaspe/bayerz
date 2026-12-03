//! A developed picture made ready for the screen: encoded values in [0, 1] (in the sensor's
//! orientation) to one word per pixel, turned upright, `0xMMRRGGBB` with 8-bit samples rounded
//! as the encoders round them. The top byte carries marks instead of alpha (the photo is drawn
//! opaque): which pixels are near white or near black, with the thresholds `bayerz analyze`
//! counts, so the darkroom can show clipping without developing again.

const std = @import("std");
const core = @import("bz_core");
const Image = core.Image;

/// Bits of a word's top byte.
pub const mark_highlight: u32 = 1 << 24;
pub const mark_shadow: u32 = 1 << 25;
pub const marks: u32 = mark_highlight | mark_shadow;
/// What a marked pixel shows instead, when asked: red for highlights, blue for shadows.
pub const highlight_color: u32 = 0xff3030;
pub const shadow_color: u32 = 0x3070ff;

/// What the GPU entry point receives as push constants; the CPU driver builds the same. One
/// invocation per output pixel.
pub const Push = extern struct {
    /// The picture's size as it is in memory.
    width: u32,
    height: u32,
    /// `core.Orientation` as its tag (1 to 8).
    orientation: u32,
    /// Where the first output word goes in the output buffer.
    offset: u32,

    pub fn init(width: u32, height: u32, orientation: core.Orientation, offset: u32) Push {
        return .{ .width = width, .height = height, .orientation = @backingInt(orientation), .offset = offset };
    }

    pub fn count(p: Push) u32 {
        return p.width * p.height;
    }
};

/// Output pixel `i` (upright, row after row) of the picture in `image.v` (a slice wrapper on the
/// CPU, a storage buffer on the GPU), with the push's fields passed one by one (a method would
/// copy the constants on the device).
pub inline fn pixel(image: anytype, i: u32, orientation: core.Orientation, width: u32, height: u32) u32 {
    const out_width = if (orientation.swapsAxes()) height else width;
    const at = orientation.unmap(i % out_width, i / out_width, width, height);
    const p = image.v[at[1] * width + at[0]];
    const v8 = core.quantize.scaled(p, 255);
    const v16 = core.quantize.scaled(p, 65535);
    const white: f32 = @floatFromInt(core.quantize.near_white);
    const black: f32 = @as(f32, @floatFromInt(core.quantize.near_black)) + 1;
    // A truncated sample `s` is at or over `near_white` when `s + ½ ≥ near_white`, at or under
    // `near_black` when it is below `near_black + 1`.
    // A plain pixel's top byte is 0xFC; the marks are its two low bits.
    var word: u32 = 0xfc000000 | @as(u32, @intFromFloat(v8[0])) << 16 | @as(u32, @intFromFloat(v8[1])) << 8 | @as(u32, @intFromFloat(v8[2]));
    if (v16[0] >= white or v16[1] >= white or v16[2] >= white) word |= mark_highlight;
    if (v16[0] < black or v16[1] < black or v16[2] < black) word |= mark_shadow;
    return word;
}

pub const Error = error{ OutOfBounds, Canceled };

/// `picture` for the screen into `out` from word `p.offset`.
pub fn into(io: std.Io, picture: Image, p: Push, out: []u32) Error!void {
    if (picture.width != p.width or picture.height != p.height) return error.OutOfBounds;
    if (@as(u64, p.offset) + p.count() > out.len) return error.OutOfBounds;
    const ctx: Context = .{ .src = .{ .v = picture.pixels }, .p = p, .out = out };
    const n = p.count();
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), n, 1 << 14);
    try core.parallel.forRange(io, n, grain, &ctx, run);
}

const Context = struct {
    src: struct { v: []const core.Pixel },
    p: Push,
    out: []u32,
};

fn run(c: *const Context, begin: usize, end: usize) void {
    const o: core.Orientation = @fromBackingInt(@intCast(c.p.orientation));
    for (begin..end) |i| c.out[c.p.offset + i] = pixel(c.src, @intCast(i), o, c.p.width, c.p.height);
}

const testing = std.testing;

test "upright words, rounded as the encoders, with marks near white and black" {
    var img = try Image.init(testing.allocator, 3, 2);
    defer img.deinit(testing.allocator);
    // Row 0: mid grey, pure red, white. Row 1: black, a channel just under the white mark, a
    // channel just over the black mark.
    const w = @as(f32, @floatFromInt(core.quantize.near_white)) / 65535;
    const b = @as(f32, @floatFromInt(core.quantize.near_black)) / 65535;
    img.row(0)[0] = .{ 0.5, 0.5, 0.5, 1 };
    img.row(0)[1] = .{ 1, 0, 0, 1 };
    img.row(0)[2] = .{ 1, 1, 1, 1 };
    img.row(1)[0] = .{ 0, 0, 0, 1 };
    img.row(1)[1] = .{ w - 1.0 / 65535.0, 0.5, 0.5, 1 };
    img.row(1)[2] = .{ b + 1.0 / 65535.0, 0.5, 0.5, 1 };
    var out: [8]u32 = @splat(0);
    try into(testing.io, img, .init(3, 2, .normal, 1), &out);
    try testing.expectEqual(@as(u32, 0), out[0]);
    try testing.expectEqual(@as(u32, 0xfc808080), out[1]);
    // Red has a channel at 1 and two at 0: both marks.
    try testing.expectEqual(@as(u32, 0xffff0000), out[2]);
    try testing.expectEqual(@as(u32, 0xfdffffff), out[3]);
    try testing.expectEqual(@as(u32, 0xfe000000), out[4]);
    try testing.expectEqual(@as(u32, 0xfc), out[5] >> 24);
    try testing.expectEqual(@as(u32, 0xfc), out[6] >> 24);

    // Turned a quarter clockwise: 2 × 3, the bottom-left source pixel first.
    var turned: [6]u32 = undefined;
    try into(testing.io, img, .init(3, 2, .rotate_90_cw, 0), &turned);
    try testing.expectEqual(out[4], turned[0]);
    try testing.expectEqual(out[1], turned[1]);
    try testing.expectEqual(out[3], turned[5]);

    try testing.expectError(error.OutOfBounds, into(testing.io, img, .init(3, 2, .normal, 3), &out));
}

test "the marks count what analyze counts" {
    // Every 16-bit sample on both sides of each threshold.
    var img = try Image.init(testing.allocator, 4, 1);
    defer img.deinit(testing.allocator);
    const samples = [4]u16{ core.quantize.near_white - 1, core.quantize.near_white, core.quantize.near_black, core.quantize.near_black + 1 };
    for (samples, img.row(0)) |s, *px| {
        const v = @as(f32, @floatFromInt(s)) / 65535;
        px.* = .{ v, v, v, 1 };
    }
    var out: [4]u32 = undefined;
    try into(testing.io, img, .init(4, 1, .normal, 0), &out);
    try testing.expectEqual(@as(u32, 0), out[0] & marks);
    try testing.expectEqual(mark_highlight, out[1] & marks);
    try testing.expectEqual(mark_shadow, out[2] & marks);
    try testing.expectEqual(@as(u32, 0), out[3] & marks);
}
