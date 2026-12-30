//! Reads a WebP picture into RGB, whole or averaged down: lossy (`vp8.zig`) or lossless
//! (`vp8l.zig`), what is see-through laid on white; of an animation, its first frame, where it
//! lies in the whole. The bytes are untrusted.

const std = @import("std");
const Allocator = std.mem.Allocator;
const shrink = @import("shrink.zig");
const vp8 = @import("vp8.zig");
const vp8l = @import("vp8l.zig");

pub const Error = shrink.Error;
pub const Picture = shrink.Picture;

/// Most chunks gone through.
const max_chunks = 1 << 16;
const max_profile = 1 << 22;

/// Whether `head`, a file's first bytes, are a WebP's.
pub fn known(head: []const u8) bool {
    return head.len >= 12 and std.mem.eql(u8, head[0..4], "RIFF") and std.mem.eql(u8, head[8..12], "WEBP");
}

const Chunks = struct {
    bytes: []const u8,
    at: usize = 0,
    seen: usize = 0,

    const Chunk = struct { kind: [4]u8, data: []const u8 };

    /// The next; null at the end. One longer than the file is given as far as it goes.
    fn next(c: *Chunks) ?Chunk {
        if (c.seen == max_chunks or c.bytes.len < c.at + 8) return null;
        c.seen += 1;
        const len = std.mem.readInt(u32, c.bytes[c.at + 4 ..][0..4], .little);
        const from = c.at + 8;
        const n = @min(len, c.bytes.len - from);
        c.at = @min(c.bytes.len, from + n + n % 2);
        return .{ .kind = c.bytes[from - 8 ..][0..4].*, .data = c.bytes[from..][0..n] };
    }

    fn find(bytes: []const u8, kind: *const [4]u8) ?[]const u8 {
        var c: Chunks = .{ .bytes = bytes };
        while (c.next()) |k| if (std.mem.eql(u8, &k.kind, kind)) return k.data;
        return null;
    }
};

/// The colour profile of `bytes`, in them; null when it has none.
pub fn profile(bytes: []const u8) ?[]const u8 {
    if (!known(bytes)) return null;
    const p = Chunks.find(bytes[12..], "ICCP") orelse return null;
    return if (p.len > max_profile) null else p;
}

/// The picture in `bytes`, its longer side at least `box` when the file's is (0: whole).
pub fn decode(gpa: Allocator, bytes: []const u8, box: u32) Error!Picture {
    if (!known(bytes)) return error.InvalidData;
    var c: Chunks = .{ .bytes = bytes[12..] };
    var alpha: ?[]const u8 = null;
    var framed = false;
    var whole: ?[2]u32 = null;
    var place: ?Place = null;
    while (c.next()) |k| {
        if (std.mem.eql(u8, &k.kind, "VP8X") and !framed and whole == null) {
            if (k.data.len >= 10) whole = .{ int24(k.data[4..7]) + 1, int24(k.data[7..10]) + 1 };
        } else if (std.mem.eql(u8, &k.kind, "ANMF") and !framed) {
            // Its place and time, then chunks of its own.
            if (k.data.len < 16) return error.InvalidData;
            c = .{ .bytes = k.data[16..] };
            framed = true;
            if (whole) |s| place = .{ .width = s[0], .height = s[1], .x = 2 * int24(k.data[0..3]), .y = 2 * int24(k.data[3..6]) };
            alpha = null;
        } else if (std.mem.eql(u8, &k.kind, "ALPH")) {
            if (alpha == null) alpha = k.data;
        } else if (std.mem.eql(u8, &k.kind, "VP8L")) {
            return lossless(gpa, k.data, place, box);
        } else if (std.mem.eql(u8, &k.kind, "VP8 ")) {
            return lossy(gpa, k.data, alpha, place, box);
        }
    }
    return error.InvalidData;
}

fn int24(b: *const [3]u8) u32 {
    return std.mem.readInt(u24, b, .little);
}

/// The size of an animation, and where its frame lies in it.
const Place = struct { width: u32, height: u32, x: u32, y: u32 };

/// Where a frame's rows go: the picture, or their place in an animation's, white around them.
const Canvas = struct {
    out: shrink.Shrink(u8),
    x: usize = 0,
    width: usize,
    below: u32 = 0,

    fn init(gpa: Allocator, width: u32, height: u32, place: ?Place, box: u32) Error!Canvas {
        const p = place orelse return .{ .out = try .init(gpa, width, height, box), .width = width };
        // A frame out of its animation: damaged.
        if (@as(u64, p.x) + width > p.width or @as(u64, p.y) + height > p.height) return error.InvalidData;
        var c: Canvas = .{ .out = try .init(gpa, p.width, p.height, box), .x = p.x, .width = width, .below = p.height - p.y - height };
        c.blank(p.y);
        return c;
    }

    fn blank(c: *Canvas, rows: u32) void {
        for (0..rows) |_| {
            @memset(c.out.line(), 255);
            c.out.push();
        }
    }

    /// The frame's next row.
    fn line(c: *Canvas) []u8 {
        const all = c.out.line();
        if (all.len != c.width * 3) @memset(all, 255);
        return all[c.x * 3 ..][0 .. c.width * 3];
    }

    fn finish(c: *Canvas, gpa: Allocator) Picture {
        c.blank(c.below);
        return c.out.finish(gpa);
    }
};

fn lossless(gpa: Allocator, data: []const u8, place: ?Place, box: u32) Error!Picture {
    var p = try vp8l.decode(gpa, data);
    defer p.deinit(gpa);
    // Whether anything is see-through at all is a bit of its own.
    const through = data[4] >> 4 & 1 == 1;
    var out: Canvas = try .init(gpa, p.width, p.height, place, box);
    for (0..p.height) |y| {
        const line = out.line();
        for (p.pixels[y * p.width ..][0..p.width], 0..) |v, x| {
            const a = if (through) v >> 24 else 255;
            for (line[x * 3 ..][0..3], [3]u5{ 16, 8, 0 }) |*o, s| o.* = onWhite(@truncate(v >> s), a);
        }
        out.out.push();
    }
    return out.finish(gpa);
}

inline fn onWhite(v: u8, a: u32) u8 {
    return if (a == 255) v else @intCast((@as(u32, v) * a + (255 - a) * 255 + 127) / 255);
}

fn lossy(gpa: Allocator, data: []const u8, coded_alpha: ?[]const u8, place: ?Place, box: u32) Error!Picture {
    var f = try vp8.decode(gpa, data);
    defer f.deinit(gpa);
    const alpha: ?[]u8 = if (coded_alpha) |a| alphaOf(gpa, a, f.width, f.height) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        // The picture is still there.
        else => null,
    } else null;
    defer if (alpha) |a| gpa.free(a);
    var out: Canvas = try .init(gpa, f.width, f.height, place, box);
    for (0..f.height) |y| {
        const line = out.line();
        f.row(y, line);
        if (alpha) |all| for (all[y * f.width ..][0..f.width], 0..) |a, x| if (a != 255) {
            for (line[x * 3 ..][0..3]) |*o| o.* = onWhite(o.*, a);
        };
        out.out.push();
    }
    return out.finish(gpa);
}

/// How much of each pixel shows, 255 all of it.
fn alphaOf(gpa: Allocator, data: []const u8, width: u32, height: u32) Error![]u8 {
    if (data.len < 1) return error.InvalidData;
    const n = @as(usize, width) * height;
    const out = try gpa.alloc(u8, n);
    errdefer gpa.free(out);
    switch (data[0] & 3) {
        0 => {
            if (data.len - 1 < n) return error.InvalidData;
            @memcpy(out, data[1..][0..n]);
        },
        1 => {
            const px = try vp8l.decodeBody(gpa, data[1..], width, height);
            defer gpa.free(px);
            for (out, px) |*o, p| o.* = @truncate(p >> 8);
        },
        else => return error.InvalidData,
    }
    const filter = data[0] >> 2 & 3;
    if (filter == 0) return out;
    for (0..height) |y| for (0..width) |x| {
        const i = y * width + x;
        const guess: u8 = if (i == 0) 0 else if (y == 0) out[i - 1] else if (x == 0) out[i - width] else switch (filter) {
            1 => out[i - 1],
            2 => out[i - width],
            else => @intCast(std.math.clamp(@as(i32, out[i - 1]) + out[i - width] - out[i - width - 1], 0, 255)),
        };
        out[i] +%= guess;
    };
    return out;
}

test {
    _ = @import("tests/webp_test.zig");
}
