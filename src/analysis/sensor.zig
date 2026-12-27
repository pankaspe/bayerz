//! What the sensor clipped: photosites of the camera's picture (its crop) at or above the white
//! level. That light is lost whatever the edit; only highlight reconstruction can guess it.

const std = @import("std");
const raw = @import("bz_raw");
const core = @import("bz_core");

pub const Error = error{
    /// Linear raw of two or four colours, or a pattern that is neither Bayer nor X-Trans.
    NotMosaic,
    /// A crop outside the sensor (`SensorImage.validate` refuses it).
    OutOfBounds,
};

/// Counts per colour of the pattern (red, green, both of them, blue), or of linear raw's pixels; a
/// monochrome sensor's all count as green.
pub const Clipping = struct {
    sites: [3]u64 = @splat(0),
    clipped: [3]u64 = @splat(0),
    /// The white level the samples were compared with.
    white: f32 = 0,

    /// The clipped share of colour `c`, 0 to 1.
    pub fn share(c: Clipping, colour: usize) f64 {
        if (c.sites[colour] == 0) return 0;
        return @as(f64, @floatFromInt(c.clipped[colour])) / @as(f64, @floatFromInt(c.sites[colour]));
    }

    /// The clipped share of all photosites.
    pub fn total(c: Clipping) f64 {
        const sites = c.sites[0] + c.sites[1] + c.sites[2];
        if (sites == 0) return 0;
        const clipped = c.clipped[0] + c.clipped[1] + c.clipped[2];
        return @as(f64, @floatFromInt(clipped)) / @as(f64, @floatFromInt(sites));
    }
};

/// The photosites of `image`'s crop at or above its white level, by colour.
pub fn clipping(image: raw.SensorImage) Error!Clipping {
    if (image.cfa) |cfa| {
        if (image.channels != 1 or cfa.cell() == null) return error.NotMosaic;
    } else if (image.channels != 1 and image.channels != 3) return error.NotMosaic;
    const crop = image.crop;
    if (crop.isEmpty() or crop.right() > image.width or crop.bottom() > image.height) return error.OutOfBounds;
    // Samples are whole numbers: a white level of 4094.5 clips at 4095.
    var limits: [3]u32 = undefined;
    for (&limits, image.white[0..3]) |*l, w| l.* = if (w <= 0) 0 else @intFromFloat(@min(@ceil(w), 65536));
    var out: Clipping = .{ .white = image.white[0] };
    var y = crop.y;
    while (y < crop.bottom()) : (y += 1) {
        const row = image.row(y);
        const cfa = image.cfa orelse {
            const n = image.channels;
            for (row[@as(usize, crop.x) * n ..][0 .. @as(usize, crop.width) * n], 0..) |v, i| {
                const colour = if (n == 1) 1 else i % 3;
                out.sites[colour] += 1;
                out.clipped[colour] += @intFromBool(v >= limits[if (n == 1) 0 else colour]);
            }
            continue;
        };
        var x = crop.x;
        while (x < crop.right()) : (x += 1) {
            const colour: usize = switch (cfa.at(x, y)) {
                0 => 0,
                2 => 2,
                else => 1,
            };
            out.sites[colour] += 1;
            out.clipped[colour] += @intFromBool(row[x] >= limits[0]);
        }
    }
    return out;
}
