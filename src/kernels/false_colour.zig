//! False colour suppression: the red and blue dots a demosaic leaves on detail finer than the
//! colour mosaic can tell apart (a sensor without a low-pass filter makes many). Each pass takes
//! the colour differences red − green and blue − green and replaces them by their median over
//! 3 × 3 pixels; green, which holds the detail, is kept as it is. A lone dot of wrong colour
//! is an outlier among its neighbours' differences and goes; a colour shared by a region, or
//! an edge between two colours, is the median and stays.

const std = @import("std");
const core = @import("bz_core");
const Allocator = std.mem.Allocator;

/// How strongly the dots are taken out: the passes run.
pub const Level = enum(u8) {
    off,
    low,
    high,

    pub fn passes(l: Level) u32 {
        return switch (l) {
            .off => 0,
            .low => 1,
            .high => 3,
        };
    }
};

pub const Mode = enum(u32) {
    /// The picture's differences into the planes.
    differences,
    /// The planes' medians back into the picture, around its green.
    medians,
};

pub const Push = extern struct {
    count: u32,
    width: u32,
    height: u32,
    mode: u32,

    /// The passes' push on a `width × height` picture; null when there is nothing to do.
    pub fn init(level: Level, width: u32, height: u32) ?Push {
        if (level.passes() == 0 or width < 3 or height < 3) return null;
        return .{ .count = width * height, .width = width, .height = height, .mode = 0 };
    }

    pub fn with(p: Push, mode: Mode) Push {
        var out = p;
        out.mode = @backingInt(mode);
        return out;
    }
};

/// Pixel `i` of the pass `p` (a pointer to a `Push`): `pic` the picture, `a` and `b` the planes
/// of red − green and blue − green.
pub inline fn pixel(p: anytype, pic: anytype, a: anytype, b: anytype, i: u32) void {
    if (p.mode == @backingInt(Mode.differences)) {
        const v = pic.v[i];
        a.v[i] = v[0] - v[1];
        b.v[i] = v[2] - v[1];
        return;
    }
    const w = p.width;
    const h = p.height;
    const x = i % w;
    const y = i / w;
    // At the picture's edges the edge pixel stands for the missing neighbours (mirrored ones
    // would outnumber it, and move a ramp's colour by a step).
    const x0 = if (x == 0) x else x - 1;
    const x2 = if (x + 1 == w) x else x + 1;
    const y0 = if (y == 0) y else y - 1;
    const y2 = if (y + 1 == h) y else y + 1;
    const rows = [3]u32{ y0 * w, y * w, y2 * w };
    const cols = [3]u32{ x0, x, x2 };
    var da: [9]f32 = undefined;
    var db: [9]f32 = undefined;
    inline for (0..3) |r| inline for (0..3) |c| {
        da[r * 3 + c] = a.v[rows[r] + cols[c]];
        db[r * 3 + c] = b.v[rows[r] + cols[c]];
    };
    const v = pic.v[i];
    const g = v[1];
    pic.v[i] = .{ g + median9(&da), g, g + median9(&db), v[3] };
}

inline fn order(v: *[9]f32, comptime i: usize, comptime j: usize) void {
    const lo = @min(v[i], v[j]);
    const hi = @max(v[i], v[j]);
    v[i] = lo;
    v[j] = hi;
}

/// The median of nine values (Paeth's network: 19 compare-exchanges).
pub inline fn median9(v: *[9]f32) f32 {
    order(v, 1, 2);
    order(v, 4, 5);
    order(v, 7, 8);
    order(v, 0, 1);
    order(v, 3, 4);
    order(v, 6, 7);
    order(v, 1, 2);
    order(v, 4, 5);
    order(v, 7, 8);
    order(v, 0, 3);
    order(v, 5, 8);
    order(v, 4, 7);
    order(v, 3, 6);
    order(v, 1, 4);
    order(v, 2, 5);
    order(v, 4, 7);
    order(v, 4, 2);
    order(v, 6, 4);
    order(v, 4, 2);
    return v[4];
}

const Pixels = struct { v: []core.Pixel };
const Plane = struct { v: []f32 };

/// Takes the false colours out of `image` (demosaiced, linear) in place, as `level` says.
pub fn apply(gpa: Allocator, io: std.Io, image: core.Image, level: Level) (Allocator.Error || error{Canceled})!void {
    const push = Push.init(level, @intCast(image.width), @intCast(image.height)) orelse return;
    const a = try gpa.alloc(f32, image.pixels.len);
    defer gpa.free(a);
    const b = try gpa.alloc(f32, image.pixels.len);
    defer gpa.free(b);
    const Ctx = struct {
        push: Push,
        pic: Pixels,
        a: Plane,
        b: Plane,

        fn rows(c: *const @This(), begin: usize, end: usize) void {
            const w = c.push.width;
            for (begin..end) |row| for (0..w) |col| pixel(&c.push, c.pic, c.a, c.b, @intCast(row * w + col));
        }
    };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), push.height, 16);
    for (0..level.passes()) |_| {
        inline for (.{ Mode.differences, Mode.medians }) |mode| {
            var ctx: Ctx = .{ .push = push.with(mode), .pic = .{ .v = image.pixels }, .a = .{ .v = a }, .b = .{ .v = b } };
            try core.parallel.forRange(io, push.height, grain, &ctx, Ctx.rows);
        }
    }
}

test {
    _ = @import("tests/false_colour_test.zig");
}
