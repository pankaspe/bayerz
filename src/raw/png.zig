//! Reads a PNG picture into RGB, whole or averaged down while read. Every colour type and
//! depth, interlaced or not; what is see-through is laid on white. The bytes are untrusted:
//! sizes are refused before anything is allocated for them. A file cut short gives the rows it
//! holds, the rest black. Checksums are not checked.

const std = @import("std");
const Allocator = std.mem.Allocator;
const shrink = @import("shrink.zig");
const Inflate = @import("Inflate.zig");

pub const Error = shrink.Error;
pub const Picture = shrink.Picture;

pub const signature = "\x89PNG\r\n\x1a\n";
/// Most bytes of a colour profile.
const max_profile = 1 << 22;
/// Most chunks gone through.
const max_chunks = 1 << 20;

const Header = struct {
    width: u32,
    height: u32,
    depth: u8,
    color: Color,
    interlaced: bool,

    fn read(b: []const u8) Error!Header {
        if (b.len != 13) return error.InvalidData;
        const h: Header = .{
            .width = std.mem.readInt(u32, b[0..4], .big),
            .height = std.mem.readInt(u32, b[4..8], .big),
            .depth = b[8],
            .color = std.enums.fromInt(Color, b[9]) orelse return error.InvalidData,
            .interlaced = b[12] == 1,
        };
        if (b[10] != 0 or b[11] != 0 or b[12] > 1) return error.InvalidData;
        const ok = switch (h.color) {
            .grey => h.depth == 1 or h.depth == 2 or h.depth == 4 or h.depth == 8 or h.depth == 16,
            .palette => h.depth == 1 or h.depth == 2 or h.depth == 4 or h.depth == 8,
            else => h.depth == 8 or h.depth == 16,
        };
        if (!ok) return error.InvalidData;
        try shrink.check(h.width, h.height);
        return h;
    }

    fn samples(h: Header) usize {
        return switch (h.color) {
            .grey, .palette => 1,
            .rgb => 3,
            .grey_alpha => 2,
            .rgb_alpha => 4,
        };
    }

    /// Bytes of a row of `width` pixels.
    fn rowBytes(h: Header, width: usize) usize {
        return (width * h.samples() * h.depth + 7) / 8;
    }

    /// Bytes from a sample to the one beside it the filters look at.
    fn step(h: Header) usize {
        return @max(1, h.samples() * h.depth / 8);
    }
};

const Color = enum(u8) { grey = 0, rgb = 2, palette = 3, grey_alpha = 4, rgb_alpha = 6 };

/// The chunks of a file, one after the other.
const Chunks = struct {
    bytes: []const u8,
    at: usize = signature.len,
    seen: usize = 0,

    const Chunk = struct { kind: [4]u8, data: []const u8, cut: bool };

    /// The next; null at the end. A chunk longer than the file is given as far as it goes.
    fn next(c: *Chunks) ?Chunk {
        if (c.seen == max_chunks or c.bytes.len < c.at + 8) return null;
        c.seen += 1;
        const len = std.mem.readInt(u32, c.bytes[c.at..][0..4], .big);
        const from = c.at + 8;
        const n = @min(len, c.bytes.len - from);
        c.at = @min(c.bytes.len, from + n + 4);
        return .{ .kind = c.bytes[from - 4 ..][0..4].*, .data = c.bytes[from..][0..n], .cut = n != len };
    }
};

fn is(kind: [4]u8, name: *const [4]u8) bool {
    return std.mem.eql(u8, &kind, name);
}

/// The colour profile of `bytes`, owned by the caller; null when it has none that can be read.
pub fn profile(gpa: Allocator, bytes: []const u8) Error!?[]u8 {
    if (!std.mem.startsWith(u8, bytes, signature)) return error.InvalidData;
    var c: Chunks = .{ .bytes = bytes };
    while (c.next()) |k| {
        if (is(k.kind, "IDAT")) return null;
        if (!is(k.kind, "iCCP")) continue;
        const end = std.mem.indexOfScalar(u8, k.data, 0) orelse return null;
        if (k.data.len < end + 2 or k.data[end + 1] != 0) return null;
        return Inflate.whole(gpa, k.data[end + 2 ..], max_profile);
    }
    return null;
}

/// The picture in `bytes`, its longer side at least `box` when the file's is (0: whole).
pub fn decode(gpa: Allocator, bytes: []const u8, box: u32) Error!Picture {
    if (!std.mem.startsWith(u8, bytes, signature)) return error.InvalidData;
    var c: Chunks = .{ .bytes = bytes };
    const first = c.next() orelse return error.InvalidData;
    if (!is(first.kind, "IHDR") or first.cut) return error.InvalidData;
    var r: Reader = .{ .h = try .read(first.data) };
    // The picture's data can be in many chunks: one after the other when it is.
    var data: []const u8 = &.{};
    var joined: std.ArrayList(u8) = .empty;
    defer joined.deinit(gpa);
    while (c.next()) |k| {
        if (is(k.kind, "IDAT")) {
            if (data.len == 0) {
                data = k.data;
            } else if (k.data.len > 0) {
                if (joined.items.len == 0) try joined.appendSlice(gpa, data);
                try joined.appendSlice(gpa, k.data);
                data = joined.items;
            }
        } else if (is(k.kind, "IEND")) break else if (is(k.kind, "PLTE")) {
            if (k.data.len % 3 != 0 or k.data.len > 256 * 3) return error.InvalidData;
            for (0..k.data.len / 3) |i| r.palette[i][0..3].* = k.data[i * 3 ..][0..3].*;
            r.colors = k.data.len / 3;
        } else if (is(k.kind, "tRNS")) switch (r.h.color) {
            .palette => for (r.palette[0..@min(256, k.data.len)], k.data[0..@min(256, k.data.len)]) |*p, a| {
                p[3] = a;
            },
            .grey, .rgb => if (k.data.len == 2 * r.h.samples()) {
                var key: [3]u16 = @splat(0);
                for (0..r.h.samples()) |i| key[i] = std.mem.readInt(u16, k.data[2 * i ..][0..2], .big);
                r.key = key;
            },
            else => {},
        };
    }
    if (data.len == 0 or (r.h.color == .palette and r.colors == 0)) return error.InvalidData;
    return if (r.h.depth == 16) r.picture(u16, gpa, data, box) else r.picture(u8, gpa, data, box);
}

const Reader = struct {
    h: Header,
    palette: [256][4]u8 = @splat(.{ 0, 0, 0, 255 }),
    colors: usize = 0,
    /// The one colour that is see-through.
    key: ?[3]u16 = null,

    fn picture(r: *const Reader, comptime T: type, gpa: Allocator, data: []const u8, box: u32) Error!Picture {
        const h = r.h;
        var out: shrink.Shrink(T) = try .init(gpa, h.width, h.height, box);
        errdefer out.deinit(gpa);
        const inflate = try Inflate.create(gpa);
        defer inflate.destroy(gpa);
        inflate.start(data);
        // The row being read and the one above, each after its filter's byte.
        const row_bytes = h.rowBytes(h.width);
        const rows = try gpa.alloc(u8, 2 * (row_bytes + 1));
        defer gpa.free(rows);
        // A pixel's samples, before they are RGB.
        const samples = try gpa.alloc(T, h.width * @as(usize, 4));
        defer gpa.free(samples);
        if (h.interlaced) {
            const n = @as(usize, h.width) * 3;
            const whole = try gpa.alloc(T, n * h.height);
            defer gpa.free(whole);
            @memset(whole, 0);
            const line = try gpa.alloc(T, n);
            defer gpa.free(line);
            const passes = [7][4]u8{ .{ 0, 0, 8, 8 }, .{ 4, 0, 8, 8 }, .{ 0, 4, 4, 8 }, .{ 2, 0, 4, 4 }, .{ 0, 2, 2, 4 }, .{ 1, 0, 2, 2 }, .{ 0, 1, 1, 2 } };
            read: for (passes, 0..) |p, i| {
                if (p[0] >= h.width or p[1] >= h.height) continue;
                const w = (h.width - p[0] - 1) / p[2] + 1;
                var lines: Lines = .init(rows, h.rowBytes(w));
                var y: usize = p[1];
                while (y < h.height) : (y += p[3]) {
                    const row = try lines.next(inflate, h.step()) orelse {
                        if (i == 0 and y == 0) return error.InvalidData;
                        break :read;
                    };
                    r.toRgb(T, row, samples[0 .. w * 4], line[0 .. w * 3]);
                    for (0..w) |x| whole[y * n + (p[0] + x * p[2]) * 3 ..][0..3].* = line[x * 3 ..][0..3].*;
                }
            }
            for (0..h.height) |y| {
                @memcpy(out.line(), whole[y * n ..][0..n]);
                out.push();
            }
        } else {
            var lines: Lines = .init(rows, row_bytes);
            for (0..h.height) |y| {
                if (try lines.next(inflate, h.step())) |row| {
                    r.toRgb(T, row, samples, out.line());
                } else if (y == 0) return error.InvalidData else @memset(out.line(), 0);
                out.push();
            }
        }
        return out.finish(gpa);
    }

    /// A row of the file's as RGB; `samples` has room for four a pixel.
    fn toRgb(r: *const Reader, comptime T: type, row: []const u8, samples: []T, out: []T) void {
        const h = r.h;
        const n = h.samples();
        const w = out.len / 3;
        if (h.color == .palette) {
            for (0..w) |x| samples[x * 4 ..][0..4].* = if (T == u8) r.palette[packed_(row, x, h.depth)] else unreachable;
            return shrink.toRgb(T, samples, 4, .rgb_alpha, false, out);
        }
        const most = (@as(u32, 1) << @intCast(h.depth)) - 1;
        const plain = T == u8 and h.depth == 8;
        const in: []const T = if (plain) row else samples;
        if (T == u16) {
            for (samples[0 .. w * n], 0..) |*s, i| s.* = std.mem.readInt(u16, row[i * 2 ..][0..2], .big);
        } else if (!plain) for (samples[0..w], 0..) |*s, x| {
            s.* = packed_(row, x, h.depth);
        };
        if (r.key) |key| {
            // Compared before a shallow grey is spread over the whole range.
            const channels: shrink.Channels = if (n == 1) .grey else .rgb;
            for (0..w) |x| {
                const p = in[x * n ..][0..n];
                const through = for (p, key[0..n]) |a, b| {
                    if (a != b) break false;
                } else true;
                const o = out[x * 3 ..][0..3];
                shrink.toRgb(T, p, n, channels, false, o);
                if (through) o.* = @splat(std.math.maxInt(T)) else if (h.depth < 8) {
                    for (o) |*v| v.* = @intCast(@as(u32, v.*) * 255 / most);
                }
            }
            return;
        }
        if (h.depth < 8) for (samples[0..w]) |*s| {
            s.* = @intCast(@as(u32, s.*) * 255 / most);
        };
        shrink.toRgb(T, in, n, switch (h.color) {
            .grey => .grey,
            .grey_alpha => .grey_alpha,
            .rgb => .rgb,
            else => .rgb_alpha,
        }, false, out);
    }
};

/// Sample `x` of a row of samples of 1 to 8 bits, the first in the highest.
fn packed_(row: []const u8, x: usize, depth: u8) u8 {
    if (depth == 8) return row[x];
    const bit = x * depth;
    return (row[bit / 8] >> @intCast(8 - depth - bit % 8)) & ((@as(u8, 1) << @intCast(depth)) - 1);
}

/// The rows of a picture, or of one pass of it, their filters undone.
const Lines = struct {
    current: []u8,
    above: []u8,

    fn init(room: []u8, row_bytes: usize) Lines {
        const half = room.len / 2;
        const l: Lines = .{ .current = room[0 .. row_bytes + 1], .above = room[half..][0 .. row_bytes + 1] };
        @memset(l.above, 0);
        return l;
    }

    /// The next row; null when the data ends before it.
    fn next(l: *Lines, inflate: *Inflate, step: usize) Error!?[]const u8 {
        if (inflate.read(l.current) != l.current.len) return null;
        const row = l.current[1..];
        switch (step) {
            inline 1, 2, 3, 4, 6, 8 => |n| if (!unfilter(n, l.current[0], row, l.above[1..])) return null,
            else => unreachable,
        }
        std.mem.swap([]u8, &l.current, &l.above);
        return row;
    }
};

/// Undoes filter `kind`; false when there is none of that number.
fn unfilter(comptime n: usize, kind: u8, row: []u8, above: []const u8) bool {
    const V = @Vector(n, u8);
    const W = @Vector(n, i16);
    const whole = row.len / n * n;
    var i: usize = 0;
    // Rows of less than a byte a sample have a step of 1, so nothing is ever left over.
    std.debug.assert(whole == row.len);
    switch (kind) {
        0 => {},
        1 => {
            var left: V = @splat(0);
            while (i < whole) : (i += n) {
                left +%= @as(V, row[i..][0..n].*);
                row[i..][0..n].* = left;
            }
        },
        2 => for (row, above) |*r, a| {
            r.* +%= a;
        },
        3 => {
            var left: V = @splat(0);
            while (i < whole) : (i += n) {
                const sum = @as(@Vector(n, u16), left) + @as(@Vector(n, u16), @as(V, above[i..][0..n].*));
                left = @as(V, row[i..][0..n].*) +% @as(V, @intCast(sum >> @splat(1)));
                row[i..][0..n].* = left;
            }
        },
        4 => {
            var left: W = @splat(0);
            var corner: W = @splat(0);
            while (i < whole) : (i += n) {
                const up: W = @as(V, above[i..][0..n].*);
                const to_left = @abs(up - corner);
                const to_up = @abs(left - corner);
                const to_corner = @abs(left + up - corner - corner);
                const other = @select(i16, to_up <= to_corner, up, corner);
                const guess = @select(i16, @select(bool, to_left <= to_up, to_left <= to_corner, @as(@Vector(n, bool), @splat(false))), left, other);
                const v = @as(V, row[i..][0..n].*) +% @as(V, @intCast(guess));
                row[i..][0..n].* = v;
                left = v;
                corner = up;
            }
        },
        else => return false,
    }
    return true;
}

test {
    _ = @import("tests/png_test.zig");
}
