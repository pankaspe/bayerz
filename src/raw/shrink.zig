//! What the readers of finished pictures hand their rows to: whole, or averaged down as they
//! come by a whole number of pixels, so that a small picture never holds a large one.

const std = @import("std");
const Allocator = std.mem.Allocator;
const jpeg = @import("jpeg.zig");

pub const Error = jpeg.Error;
pub const max_pixels = jpeg.max_pixels;

/// RGB, three samples a pixel, row after row, in the file's own colour space.
pub const Samples = union(enum) {
    bytes: []u8,
    words: []u16,
};

pub const Picture = struct {
    width: u32,
    height: u32,
    /// The size of the file's own.
    full_width: u32,
    full_height: u32,
    samples: Samples,

    pub fn deinit(p: *Picture, gpa: Allocator) void {
        switch (p.samples) {
            inline else => |s| gpa.free(s),
        }
        p.* = undefined;
    }
};

/// Refuses a size nothing is allocated for.
pub fn check(width: u64, height: u64) Error!void {
    if (width == 0 or height == 0) return error.InvalidData;
    if (width > std.math.maxInt(u32) or height > std.math.maxInt(u32)) return error.Unsupported;
    if (width * height > max_pixels) return error.Unsupported;
}

/// The rows of a picture of `T` (`u8` or `u16`) samples. What is never given stays black.
pub fn Shrink(comptime T: type) type {
    return struct {
        width: u32,
        height: u32,
        /// Pixels made one, on each side.
        k: u32,
        out_w: u32,
        out_h: u32,
        out: []T,
        /// The row being filled and the sums of those before it; empty when nothing is averaged.
        row: []T = &.{},
        sums: []u64 = &.{},
        y: u32 = 0,

        const Self = @This();

        /// The longer side comes out at least `box` when the picture's is (0: whole).
        pub fn init(gpa: Allocator, width: u32, height: u32, box: u32) Error!Self {
            try check(width, height);
            const k = if (box == 0) 1 else @max(1, @max(width, height) / box);
            const w = (width - 1) / k + 1;
            const h = (height - 1) / k + 1;
            const out = try gpa.alloc(T, @as(usize, w) * h * 3);
            errdefer gpa.free(out);
            @memset(out, 0);
            var s: Self = .{ .width = width, .height = height, .k = k, .out_w = w, .out_h = h, .out = out };
            if (k > 1) {
                s.row = try gpa.alloc(T, @as(usize, width) * 3);
                errdefer gpa.free(s.row);
                s.sums = try gpa.alloc(u64, @as(usize, w) * 3);
                @memset(s.sums, 0);
            }
            return s;
        }

        pub fn deinit(s: *Self, gpa: Allocator) void {
            gpa.free(s.out);
            gpa.free(s.row);
            gpa.free(s.sums);
            s.* = undefined;
        }

        /// Where the next row goes: `width` pixels, all to be written before `push`.
        pub fn line(s: *Self) []T {
            if (s.k > 1) return s.row;
            const n = @as(usize, s.width) * 3;
            return s.out[s.y * n ..][0..n];
        }

        pub fn push(s: *Self) void {
            defer s.y += 1;
            if (s.k == 1) return;
            const k: usize = s.k;
            var cells = std.mem.window(T, s.row, k * 3, k * 3);
            var at: usize = 0;
            while (cells.next()) |cell| : (at += 3) {
                var sum: @Vector(3, u64) = @splat(0);
                var i: usize = 0;
                while (i < cell.len) : (i += 3) sum += @as(@Vector(3, u64), @as(@Vector(3, T), cell[i..][0..3].*));
                s.sums[at..][0..3].* = @as(@Vector(3, u64), s.sums[at..][0..3].*) + sum;
            }
            const rows = s.y % s.k + 1;
            if (rows != s.k and s.y + 1 != s.height) return;
            const n = @as(usize, s.out_w) * 3;
            const last = s.width - (s.out_w - 1) * s.k;
            for (s.out[s.y / s.k * n ..][0..n], s.sums, 0..) |*o, v, i| {
                const count = @as(u64, rows) * if (i / 3 + 1 == s.out_w) last else s.k;
                o.* = @intCast((v + count / 2) / count);
            }
            @memset(s.sums, 0);
        }

        /// The picture, now the caller's.
        pub fn finish(s: *Self, gpa: Allocator) Picture {
            gpa.free(s.row);
            gpa.free(s.sums);
            defer s.* = undefined;
            return .{
                .width = s.out_w,
                .height = s.out_h,
                .full_width = s.width,
                .full_height = s.height,
                .samples = if (T == u8) .{ .bytes = s.out } else .{ .words = s.out },
            };
        }
    };
}

/// What the samples of a pixel are, in their order.
pub const Channels = enum {
    grey,
    grey_alpha,
    rgb,
    rgb_alpha,

    pub fn count(c: Channels) usize {
        return switch (c) {
            .grey => 1,
            .grey_alpha => 2,
            .rgb => 3,
            .rgb_alpha => 4,
        };
    }
};

/// Pixels of `stride` samples as RGB, on white where they let it through. `premultiplied`:
/// their colour is already less by it.
pub fn toRgb(comptime T: type, in: []const T, stride: usize, channels: Channels, premultiplied: bool, out: []T) void {
    switch (channels) {
        inline else => |c| switch (stride) {
            inline 1, 2, 3, 4 => |n| if (n >= comptime c.count()) rgbOf(T, in, n, c, premultiplied, out),
            else => rgbOf(T, in, stride, c, premultiplied, out),
        },
    }
}

inline fn rgbOf(comptime T: type, in: []const T, stride: usize, comptime c: Channels, premultiplied: bool, out: []T) void {
    const most: u64 = std.math.maxInt(T);
    for (0..out.len / 3) |i| {
        const p = in[i * stride ..][0..comptime c.count()];
        var v: [3]T = switch (c) {
            .grey, .grey_alpha => @splat(p[0]),
            .rgb, .rgb_alpha => p[0..3].*,
        };
        if (c == .grey_alpha or c == .rgb_alpha) {
            const a: u64 = p[p.len - 1];
            if (a != most) for (&v) |*x| {
                const own = if (premultiplied) x.* * most else x.* * a;
                x.* = @intCast(@min(most, (own + (most - a) * most + most / 2) / most));
            };
        }
        out[i * 3 ..][0..3].* = v;
    }
}

test {
    _ = @import("tests/shrink_test.zig");
}
