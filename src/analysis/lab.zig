//! From the encoded sRGB samples of a picture to CIE Lab (D65), the space lightness and colour
//! differences are measured in.

const std = @import("std");
const core = @import("bz_core");
const codec = @import("bz_codec");
const Allocator = std.mem.Allocator;
const Raster = codec.Raster;

/// What the conversion needs, built once per picture: the linear value of every 16-bit sample,
/// and the matrix and white of sRGB.
pub const Converter = struct {
    linear: []f32,
    to_xyz: core.Mat3,
    white: core.color.Xyz,

    pub fn init(gpa: Allocator) Allocator.Error!Converter {
        const linear = try gpa.alloc(f32, 65536);
        var i: usize = 0;
        while (i < linear.len) : (i += 3) {
            // Three samples at a time: the decoder leaves the fourth lane (alpha) as it is.
            var v: core.Pixel = @splat(0);
            inline for (0..3) |k| v[k] = @as(f32, @floatFromInt(@min(i + k, 65535))) / 65535;
            const d: [4]f32 = core.transfer.srgbDecode(v);
            for (0..3) |k| if (i + k < linear.len) {
                linear[i + k] = d[k];
            };
        }
        return .{
            .linear = linear,
            .to_xyz = core.color.Primaries.srgb.rgbToXyz().?,
            .white = core.color.xyzOf(core.color.illuminant.d65, 1),
        };
    }

    pub fn deinit(c: *Converter, gpa: Allocator) void {
        gpa.free(c.linear);
        c.* = undefined;
    }

    /// The Lab of pixel `i` of `r` (RGB).
    pub fn of(c: *const Converter, r: Raster, i: usize) core.color.Lab {
        const s = sample16(r, i);
        const rgb: [3]f64 = .{ c.linear[s[0]], c.linear[s[1]], c.linear[s[2]] };
        return core.color.xyzToLab(c.to_xyz.apply(rgb), c.white);
    }
};

/// Pixel `i` of `r` (RGB) as three 16-bit samples (8-bit ones scaled: 255 is 65535).
pub fn sample16(r: Raster, i: usize) [3]u16 {
    return switch (r.samples) {
        .@"8" => |s| .{ @as(u16, s[i * 3]) * 257, @as(u16, s[i * 3 + 1]) * 257, @as(u16, s[i * 3 + 2]) * 257 },
        .@"16" => |s| s[i * 3 ..][0..3].*,
    };
}
