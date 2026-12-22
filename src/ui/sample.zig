//! The sample photo of the settings: a small picture that travels with the program, with a sun
//! clipped to white and rocks clipped to black, so that what lies behind a photo, its frame and
//! the clipping marks can be judged without one open.

const std = @import("std");
const Allocator = std.mem.Allocator;
const core = @import("bz_core");
const kernels = @import("bz_kernels");

const file = @embedFile("sample/grignetta.png");

/// Its colours in a tone of the frame: `0xffRRGGBB`, rows from the top.
pub const Sample = struct {
    width: u32,
    height: u32,
    pixels: []const u32,

    pub fn init(gpa: Allocator) Allocator.Error!Sample {
        return read(gpa, file) catch |err| switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            // Our own file, read whole in the tests.
            error.Malformed => unreachable,
        };
    }

    pub fn deinit(s: *Sample, gpa: Allocator) void {
        gpa.free(s.pixels);
        s.* = undefined;
    }

    /// The sample `width` × `height` pixels into `out` (row by row), its clipped lights and
    /// darks marked as the canvas marks a photo's: whole pixels of colour, or `stripes`.
    pub fn draw(s: *const Sample, width: u32, height: u32, stripes: bool, out: []u32) void {
        std.debug.assert(out.len == @as(usize, width) * height);
        for (0..height) |y| {
            const v = place(y, height, s.height);
            for (0..width) |x| {
                const u = place(x, width, s.width);
                var c: u32 = 0xff000000;
                inline for (.{ 16, 8, 0 }) |sh| {
                    const top = mix(s.channel(u.at, v.at, sh), s.channel(u.next, v.at, sh), u.share);
                    const low = mix(s.channel(u.at, v.next, sh), s.channel(u.next, v.next, sh), u.share);
                    c |= @as(u32, @intFromFloat(@round(mix(top, low, v.share)))) << sh;
                }
                const marks = clipped(c);
                const px: u32 = @intCast(x);
                const py: u32 = @intCast(y);
                if (marks.shadow and (!stripes or kernels.ui.onStripe(px, py, false))) c = 0xff000000 | kernels.display.shadow_color;
                if (marks.highlight and (!stripes or kernels.ui.onStripe(px, py, true))) c = 0xff000000 | kernels.display.highlight_color;
                out[y * width + x] = c;
            }
        }
    }

    fn channel(s: *const Sample, x: u32, y: u32, comptime shift: u5) f32 {
        return @floatFromInt((s.pixels[@as(usize, y) * s.width + x] >> shift) & 0xff);
    }
};

/// Whether a colour has a channel near white, one near black: the canvas's own limits.
pub fn clipped(color: u32) struct { highlight: bool, shadow: bool } {
    var high = false;
    var low = false;
    inline for (.{ 16, 8, 0 }) |sh| {
        const v: u16 = @intCast(((color >> sh) & 0xff) * 257);
        if (v >= core.quantize.near_white) high = true;
        if (v <= core.quantize.near_black) low = true;
    }
    return .{ .highlight = high, .shadow = low };
}

const Place = struct { at: u32, next: u32, share: f32 };

/// Where pixel `i` of `n` lies among `of` pixels, between two of them.
fn place(i: usize, n: u32, of: u32) Place {
    const p = (@as(f32, @floatFromInt(i)) + 0.5) * @as(f32, @floatFromInt(of)) / @as(f32, @floatFromInt(n)) - 0.5;
    const c = std.math.clamp(p, 0, @as(f32, @floatFromInt(of - 1)));
    const at: u32 = @intFromFloat(@floor(c));
    return .{ .at = at, .next = @min(at + 1, of - 1), .share = c - @floor(c) };
}

fn mix(a: f32, b: f32, share: f32) f32 {
    return a + (b - a) * share;
}

/// A PNG of 8-bit RGB, not interlaced: all this one needs to be.
fn read(gpa: Allocator, bytes: []const u8) error{ OutOfMemory, Malformed }!Sample {
    if (!std.mem.startsWith(u8, bytes, "\x89PNG\r\n\x1a\n")) return error.Malformed;
    var width: u32 = 0;
    var height: u32 = 0;
    var data: std.ArrayList(u8) = .empty;
    defer data.deinit(gpa);
    var at: usize = 8;
    while (at + 12 <= bytes.len) {
        const len = std.mem.readInt(u32, bytes[at..][0..4], .big);
        if (len > bytes.len - at - 12) return error.Malformed;
        const kind = bytes[at + 4 ..][0..4];
        const body = bytes[at + 8 ..][0..len];
        at += 12 + len;
        if (std.mem.eql(u8, kind, "IHDR")) {
            if (len != 13 or !std.mem.eql(u8, body[8..13], &.{ 8, 2, 0, 0, 0 })) return error.Malformed;
            width = std.mem.readInt(u32, body[0..4], .big);
            height = std.mem.readInt(u32, body[4..8], .big);
        } else if (std.mem.eql(u8, kind, "IDAT")) try data.appendSlice(gpa, body);
    }
    if (width == 0 or height == 0 or width > 4096 or height > 4096) return error.Malformed;

    const stride = @as(usize, width) * 3;
    const rows = try gpa.alloc(u8, (stride + 1) * height);
    defer gpa.free(rows);
    const window = try gpa.alloc(u8, std.compress.flate.max_window_len);
    defer gpa.free(window);
    var in: std.Io.Reader = .fixed(data.items);
    var inflate: std.compress.flate.Decompress = .init(&in, .zlib, window);
    inflate.reader.readSliceAll(rows) catch return error.Malformed;

    const pixels = try gpa.alloc(u32, @as(usize, width) * height);
    errdefer gpa.free(pixels);
    for (0..height) |y| {
        const row = rows[y * (stride + 1) ..][0 .. stride + 1];
        const line = row[1..];
        const above: ?[]const u8 = if (y > 0) rows[(y - 1) * (stride + 1) + 1 ..][0..stride] else null;
        for (line, 0..) |*b, i| {
            const left: u8 = if (i >= 3) line[i - 3] else 0;
            const up: u8 = if (above) |a| a[i] else 0;
            const corner: u8 = if (above) |a| (if (i >= 3) a[i - 3] else 0) else 0;
            b.* +%= switch (row[0]) {
                0 => 0,
                1 => left,
                2 => up,
                3 => @intCast((@as(u16, left) + up) / 2),
                4 => paeth(left, up, corner),
                else => return error.Malformed,
            };
        }
        for (pixels[y * width ..][0..width], 0..) |*p, x| p.* = 0xff000000 | @as(u32, line[x * 3]) << 16 | @as(u32, line[x * 3 + 1]) << 8 | line[x * 3 + 2];
    }
    return .{ .width = width, .height = height, .pixels = pixels };
}

fn paeth(a: u8, b: u8, c: u8) u8 {
    const p = @as(i32, a) + b - c;
    const pa = @abs(p - a);
    const pb = @abs(p - b);
    const pc = @abs(p - c);
    return if (pa <= pb and pa <= pc) a else if (pb <= pc) b else c;
}
