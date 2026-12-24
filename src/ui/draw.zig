//! The packet a frame leaves for the renderer: shapes and text in physical pixels, in drawing
//! order, with clips. Replayed into anything with the renderer's calls (`bz_render.Renderer`).

const std = @import("std");
const Font = @import("bz_font").Font;

pub const Weight = enum(u1) { regular, semibold };

/// Physical pixels, edges anywhere.
pub const Area = struct { x0: f32, y0: f32, x1: f32, y1: f32 };

/// Whole physical pixels: [x0, x1) × [y0, y1).
pub const Box = struct { x0: i32, y0: i32, x1: i32, y1: i32 };

pub const Draw = union(enum) {
    rect: struct { area: Area, color: u32, radius: f32 = 0, border: f32 = 0 },
    line: struct { ax: f32, ay: f32, bx: f32, by: f32, width: f32, color: u32 },
    /// One line from the pen at `x` on the baseline `y`, `px` pixels per em.
    text: struct { weight: Weight, px: f32, x: f32, y: f32, s: []const u8, color: u32 },
    /// A shape drawn like a glyph (the logo), its origin at `x` on the baseline `y`.
    shape: struct { shape: *const Font.Shape, px: f32, x: f32, y: f32, color: u32 },
    /// A part of one of the renderer's photos (`bz_render.Renderer.photo`) into `box`; `stamp`
    /// changes whenever the photo's pixels do, so the frame is drawn again.
    photo: Photo,
    /// Pixels (`0xAARRGGBB`, straight alpha, the frame's own) stretched into `box`, nearest.
    image: Image,
    push_clip: Box,
    pop_clip,
};

pub const Photo = struct {
    /// Where it is among the photos: its first word, its size.
    offset: u32,
    width: u32,
    height: u32,
    /// The part drawn, in its pixels.
    part_x: u32,
    part_y: u32,
    part_width: u32,
    part_height: u32,
    /// Physical pixels; may reach outside the frame (it is clipped).
    x: i32,
    y: i32,
    box_width: u32,
    box_height: u32,
    highlights: bool,
    shadows: bool,
    /// The marks as stripes.
    stripes: bool = false,
    stamp: u64,
};

pub const Image = struct {
    box: Box,
    width: u32,
    height: u32,
    pixels: []const u32,
};

/// Plays `draws` into `r`, a renderer between its `begin` and `end`; `faces` holds its faces
/// for the regular and the semibold weight.
pub fn replay(draws: []const Draw, r: anytype, faces: anytype) !void {
    const R = @typeInfo(@TypeOf(r)).pointer.child;
    for (draws) |d| switch (d) {
        .rect => |v| try r.rect(R.Rect{ .x0 = v.area.x0, .y0 = v.area.y0, .x1 = v.area.x1, .y1 = v.area.y1 }, R.Style{ .color = v.color, .radius = v.radius, .border = v.border }),
        .line => |v| try r.line(v.ax, v.ay, v.bx, v.by, v.width, v.color),
        .text => |v| _ = try r.text(faces[@backingInt(v.weight)], v.px, v.x, v.y, v.s, v.color),
        .shape => |v| try r.shape(v.shape, v.px, v.x, v.y, v.color),
        .photo => |v| try r.photo(
            R.Photo{ .offset = v.offset, .width = v.width, .height = v.height },
            R.Part{ .x = v.part_x, .y = v.part_y, .width = v.part_width, .height = v.part_height },
            v.x,
            v.y,
            v.box_width,
            v.box_height,
            R.Marks{ .highlights = v.highlights, .shadows = v.shadows, .stripes = v.stripes },
        ),
        .image => |v| if (v.box.x1 > v.box.x0 and v.box.y1 > v.box.y0)
            try r.imageOnce(v.width, v.height, v.pixels, v.box.x0, v.box.y0, @intCast(v.box.x1 - v.box.x0), @intCast(v.box.y1 - v.box.y0)),
        .push_clip => |b| try r.pushClip(R.Box{ .x0 = b.x0, .y0 = b.y0, .x1 = b.x1, .y1 = b.y1 }),
        .pop_clip => r.popClip(),
    };
}

/// `src` (words, `width` × `height`) into `out` (`out_w` × `out_h`): each pixel the mean of
/// those it covers, or the nearest when made larger.
pub fn resample(src: []const u32, width: u32, height: u32, out: []u32, out_w: u32, out_h: u32) void {
    for (0..out_h) |y| {
        const y0: usize = y * height / out_h;
        const y1: usize = @max(y0 + 1, (y + 1) * height / out_h);
        for (0..out_w) |x| {
            const x0: usize = x * width / out_w;
            const x1: usize = @max(x0 + 1, (x + 1) * width / out_w);
            var r: u32 = 0;
            var g: u32 = 0;
            var b: u32 = 0;
            for (y0..y1) |sy| for (src[sy * width + x0 .. sy * width + x1]) |w| {
                r += w >> 16 & 0xff;
                g += w >> 8 & 0xff;
                b += w & 0xff;
            };
            const n: u32 = @intCast((y1 - y0) * (x1 - x0));
            out[y * out_w + x] = 0xff000000 | (r + n / 2) / n << 16 | (g + n / 2) / n << 8 | (b + n / 2) / n;
        }
    }
}

/// A digest of a packet, to tell whether a frame shows anything new.
pub fn hash(draws: []const Draw, width: u32, height: u32) u64 {
    var h: std.hash.Wyhash = .init(0);
    word(&h, width);
    word(&h, height);
    for (draws) |d| {
        word(&h, @backingInt(std.meta.activeTag(d)));
        switch (d) {
            .rect => |v| words(&h, .{ v.area.x0, v.area.y0, v.area.x1, v.area.y1, v.color, v.radius, v.border }),
            .line => |v| words(&h, .{ v.ax, v.ay, v.bx, v.by, v.width, v.color }),
            .text => |v| {
                words(&h, .{ @as(u32, @backingInt(v.weight)), v.px, v.x, v.y, v.color, @as(u32, @truncate(v.s.len)) });
                h.update(v.s);
            },
            .shape => |v| words(&h, .{ @as(u32, v.shape.id), v.px, v.x, v.y, v.color }),
            .photo => |v| {
                words(&h, .{ v.offset, v.width, v.height, v.part_x, v.part_y, v.part_width, v.part_height, v.x, v.y, v.box_width, v.box_height });
                words(&h, .{ @as(u32, @intFromBool(v.highlights)) | @as(u32, @intFromBool(v.shadows)) << 1 | @as(u32, @intFromBool(v.stripes)) << 2, @as(u32, @truncate(v.stamp)), @as(u32, @truncate(v.stamp >> 32)) });
            },
            .image => |v| {
                words(&h, .{ v.box.x0, v.box.y0, v.box.x1, v.box.y1, v.width, v.height });
                h.update(std.mem.sliceAsBytes(v.pixels));
            },
            .push_clip => |b| words(&h, .{ b.x0, b.y0, b.x1, b.y1 }),
            .pop_clip => {},
        }
    }
    return h.final();
}

fn words(h: *std.hash.Wyhash, values: anytype) void {
    inline for (values) |v| word(h, @bitCast(v));
}

fn word(h: *std.hash.Wyhash, v: u32) void {
    h.update(std.mem.asBytes(&v));
}
