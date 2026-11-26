//! A part of a picture at a smaller size: each pixel of the result is the mean of the area of
//! the source it covers, weighed by how much of each source pixel falls in it (a box filter,
//! exact at any ratio). Run on scene-referred light, so a mean of light is the light of the
//! area. At the same size it is a plain copy of the part.

const std = @import("std");
const core = @import("bz_core");
const Image = core.Image;

/// What the GPU entry point receives as push constants; the CPU driver builds the same.
pub const Push = extern struct {
    /// The width of the whole source (its row length).
    stride: u32,
    /// The part of the source, in its pixels.
    x: u32,
    y: u32,
    src_width: u32,
    src_height: u32,
    /// The size of the result: at most the part's.
    width: u32,
    height: u32,

    pub fn count(p: Push) u32 {
        return p.width * p.height;
    }
};

/// The longest side of a part: `src_width × width` fits in 32 bits.
pub const max_side = 65535;

pub const Error = error{
    /// A part outside the source, empty, or smaller than the result.
    OutOfBounds,
    Canceled,
};

/// Whether `p` is a part of a `width` × `height` source no smaller than the result.
pub fn valid(p: Push, width: u32, height: u32) bool {
    // Positions are counted in units of a result pixel: they must fit in 32 bits.
    if (p.src_width > max_side or p.src_height > max_side) return false;
    if (p.src_width == 0 or p.src_height == 0 or p.width == 0 or p.height == 0) return false;
    if (p.width > p.src_width or p.height > p.src_height) return false;
    if (p.stride != width) return false;
    return @as(u64, p.x) + p.src_width <= width and @as(u64, p.y) + p.src_height <= height;
}

/// Pixel (`ox`, `oy`) of the result. `src.v[i]` is pixel `i` of the source (a slice wrapper on
/// the CPU, a storage buffer on the GPU). Where areas start and end is worked out in whole
/// numbers (a result pixel spans `src_width` units of `1 / width` of a source pixel): the
/// device's division is not exact, and a border a hair off would let a neighbour in.
pub inline fn pixel(src: anytype, p: Push, ox: u32, oy: u32) core.Pixel {
    if (p.width == p.src_width and p.height == p.src_height) return src.v[(p.y + oy) * p.stride + p.x + ox];
    const x0 = ox * p.src_width;
    const x1 = x0 + p.src_width;
    const y0 = oy * p.src_height;
    const y1 = y0 + p.src_height;
    const first_x = x0 / p.width;
    const last_x = @min((x1 + p.width - 1) / p.width, p.src_width);
    const first_y = y0 / p.height;
    const last_y = @min((y1 + p.height - 1) / p.height, p.src_height);
    var sum: core.Pixel = @splat(0);
    var total: f32 = 0;
    var sy = first_y;
    while (sy < last_y) : (sy += 1) {
        const wy: f32 = @floatFromInt(@min((sy + 1) * p.height, y1) - @max(sy * p.height, y0));
        const base = (p.y + sy) * p.stride + p.x;
        var sx = first_x;
        while (sx < last_x) : (sx += 1) {
            const wx: f32 = @floatFromInt(@min((sx + 1) * p.width, x1) - @max(sx * p.width, x0));
            const w = wx * wy;
            sum += src.v[base + sx] * core.simd.splat(w);
            total += w;
        }
    }
    // A scalar reciprocal, the same on both.
    return sum * core.simd.splat(1 / total);
}

/// The part `p` of `src` at the result's size, into `out` (`p.width` × `p.height`).
pub fn into(io: std.Io, src: Image, p: Push, out: Image) Error!void {
    if (!valid(p, src.width, src.height) or out.width != p.width or out.height != p.height) return error.OutOfBounds;
    const ctx: Context = .{ .src = .{ .v = src.pixels }, .p = p, .out = out };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), out.height, 8);
    try core.parallel.forRange(io, out.height, grain, &ctx, band);
}

/// The part `p` of `src` at the result's size, in a new image the caller frees.
pub fn part(gpa: std.mem.Allocator, io: std.Io, src: Image, p: Push) (Error || Image.InitError)!Image {
    var out = try Image.init(gpa, p.width, p.height);
    errdefer out.deinit(gpa);
    try into(io, src, p, out);
    return out;
}

const Context = struct {
    src: struct { v: []const core.Pixel },
    p: Push,
    out: Image,
};

fn band(c: *const Context, begin: usize, end: usize) void {
    for (begin..end) |y| {
        const row = c.out.row(@intCast(y));
        for (row, 0..) |*px, x| px.* = pixel(c.src, c.p, @intCast(x), @intCast(y));
    }
}

const testing = std.testing;

fn filled(gpa: std.mem.Allocator, w: u32, h: u32) !Image {
    const img = try Image.init(gpa, w, h);
    for (0..h) |y| for (img.row(@intCast(y)), 0..) |*px, x| {
        px.* = .{ @floatFromInt(x), @floatFromInt(y), @floatFromInt(x * y % 7), 1 };
    };
    return img;
}

test "the same size is a copy of the part" {
    var src = try filled(testing.allocator, 10, 8);
    defer src.deinit(testing.allocator);
    const p: Push = .{ .stride = 10, .x = 3, .y = 2, .src_width = 4, .src_height = 5, .width = 4, .height = 5 };
    var out = try part(testing.allocator, testing.io, src, p);
    defer out.deinit(testing.allocator);
    for (0..5) |y| for (0..4) |x| {
        try testing.expectEqual(src.row(@intCast(y + 2))[x + 3], out.row(@intCast(y))[x]);
    };
}

test "a whole ratio averages blocks; any ratio keeps the mean" {
    var src = try filled(testing.allocator, 12, 9);
    defer src.deinit(testing.allocator);
    // 12 × 9 to 4 × 3: blocks of 3 × 3.
    var a = try part(testing.allocator, testing.io, src, .{ .stride = 12, .x = 0, .y = 0, .src_width = 12, .src_height = 9, .width = 4, .height = 3 });
    defer a.deinit(testing.allocator);
    const centre: [4]f32 = a.row(1)[1]; // source x 3..5, y 3..5
    try testing.expectApproxEqAbs(@as(f32, 4), centre[0], 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 4), centre[1], 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 1), centre[3], 1e-6);

    // 12 × 9 to 5 × 4: the mean of the whole is kept (every source pixel weighs its area).
    var b = try part(testing.allocator, testing.io, src, .{ .stride = 12, .x = 0, .y = 0, .src_width = 12, .src_height = 9, .width = 5, .height = 4 });
    defer b.deinit(testing.allocator);
    var mean_src: f64 = 0;
    for (src.pixels) |px| mean_src += px[0];
    mean_src /= 108;
    var mean_out: f64 = 0;
    for (b.pixels) |px| mean_out += px[0];
    mean_out /= 20;
    try testing.expectApproxEqAbs(mean_src, mean_out, 1e-4);
}

test "what is refused" {
    var src = try filled(testing.allocator, 8, 8);
    defer src.deinit(testing.allocator);
    var out = try Image.init(testing.allocator, 4, 4);
    defer out.deinit(testing.allocator);
    for ([_]Push{
        .{ .stride = 8, .x = 5, .y = 0, .src_width = 4, .src_height = 4, .width = 4, .height = 4 }, // past the right
        .{ .stride = 8, .x = 0, .y = 0, .src_width = 2, .src_height = 4, .width = 4, .height = 4 }, // larger result
        .{ .stride = 8, .x = 0, .y = 0, .src_width = 0, .src_height = 4, .width = 4, .height = 4 },
        .{ .stride = 7, .x = 0, .y = 0, .src_width = 4, .src_height = 4, .width = 4, .height = 4 },
    }) |p| try testing.expectError(error.OutOfBounds, into(testing.io, src, p, out));
}
