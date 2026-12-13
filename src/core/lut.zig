//! Colour transforms made of lookup tables, the way ICC profiles hold them (lut8, lut16,
//! lutAtoB, lutBtoA): curves, a matrix, a grid of samples read by multilinear interpolation,
//! curves again, in the order each kind of table states. Values on both sides are in [0, 1];
//! what they mean (device values, or the connection space as `Pcs` encodes it) is the
//! profile's. `Output` is a profile's way from the connection space to a device's values.

const std = @import("std");
const color = @import("color.zig");
const profile = @import("profile.zig");

/// The most channels on either side of a table read: RGB, CMYK, and the 3 of the connection space.
pub const max_channels = 4;
pub const Values = [max_channels]f64;

/// A grid of samples over the inputs (the last input varies fastest), `outputs` samples a point.
pub const Clut = struct {
    inputs: u8,
    outputs: u8,
    /// Points along each input axis, at least 2.
    grid: [max_channels]u8,
    /// Samples in [0, 1].
    data: []const f32,

    /// Samples the grid must hold.
    pub fn samples(inputs: u8, outputs: u8, grid: [max_channels]u8) u64 {
        var n: u64 = outputs;
        for (grid[0..inputs]) |g| n *= g;
        return n;
    }

    /// The grid read at `in` (clamped to [0, 1]) by multilinear interpolation.
    pub fn eval(c: Clut, in: Values) Values {
        var base: usize = 0;
        var frac: Values = @splat(0);
        var stride: [max_channels]usize = undefined;
        var s: usize = c.outputs;
        var d: usize = c.inputs;
        while (d > 0) {
            d -= 1;
            stride[d] = s;
            s *= c.grid[d];
        }
        for (0..c.inputs) |k| {
            const last: f64 = @floatFromInt(c.grid[k] - 1);
            const at = std.math.clamp(in[k], 0, 1) * last;
            const i: usize = @min(@as(usize, @intFromFloat(at)), c.grid[k] - 2);
            frac[k] = at - @as(f64, @floatFromInt(i));
            base += i * stride[k];
        }
        var out: Values = @splat(0);
        const corners = @as(usize, 1) << @intCast(c.inputs);
        for (0..corners) |corner| {
            var w: f64 = 1;
            var at = base;
            for (0..c.inputs) |k| {
                if (corner >> @intCast(k) & 1 == 1) {
                    w *= frac[k];
                    at += stride[k];
                } else w *= 1 - frac[k];
            }
            if (w == 0) continue;
            for (0..c.outputs) |o| out[o] += w * c.data[at + o];
        }
        return out;
    }
};

/// Three values times a matrix, plus an offset (lutAtoB and lutBtoA have one; lut8 and lut16
/// none).
pub const Matrix = struct {
    m: [3][3]f64,
    offset: [3]f64 = @splat(0),
};

pub const Stage = union(enum) {
    /// One curve a channel.
    curves: []const profile.Curve,
    matrix: Matrix,
    clut: Clut,
};

pub const Lut = struct {
    inputs: u8,
    outputs: u8,
    stages: []const Stage,

    /// `in` through every stage, each result clamped to [0, 1] as ICC asks.
    pub fn eval(l: Lut, in: Values) Values {
        var v = in;
        for (&v) |*x| x.* = std.math.clamp(x.*, 0, 1);
        for (l.stages) |s| switch (s) {
            .curves => |cs| for (cs, 0..) |c, k| {
                v[k] = c.decode(v[k]);
            },
            .matrix => |m| {
                var r: Values = v;
                for (0..3) |row| {
                    r[row] = std.math.clamp(m.m[row][0] * v[0] + m.m[row][1] * v[1] + m.m[row][2] * v[2] + m.offset[row], 0, 1);
                }
                v = r;
            },
            .clut => |c| {
                v = c.eval(v);
                for (&v) |*x| x.* = std.math.clamp(x.*, 0, 1);
            },
        };
        return v;
    }
};

/// How a table's side in the connection space encodes its colour.
pub const Pcs = enum {
    /// XYZ as u1Fixed15: 1.0 is 32768 of 65535.
    xyz,
    /// Lab as version 4 encodes it: L 0 to 100, a and b −128 to 127.
    lab,
    /// Lab as lut16 tables encode it (version 2's 16-bit form): L 100 and a, b 0 at 0xff00
    /// and 0x8000.
    lab_legacy,

    /// `xyz` (relative to ICC's D50 white) as the table's inputs.
    pub fn encode(p: Pcs, xyz: color.Xyz) Values {
        switch (p) {
            .xyz => return .{ xyz[0] * 32768 / 65535, xyz[1] * 32768 / 65535, xyz[2] * 32768 / 65535, 0 },
            .lab, .lab_legacy => {
                const lab = color.xyzToLab(xyz, profile.pcs_white);
                if (p == .lab) return .{ lab.l / 100, (lab.a + 128) / 255, (lab.b + 128) / 255, 0 };
                return .{ lab.l / 100 * 65280 / 65535, (lab.a + 128) * 256 / 65535, (lab.b + 128) * 256 / 65535, 0 };
            },
        }
    }

    /// The colour a table's outputs `v` encode.
    pub fn decode(p: Pcs, v: Values) color.Xyz {
        return switch (p) {
            .xyz => .{ v[0] * 65535 / 32768, v[1] * 65535 / 32768, v[2] * 65535 / 32768 },
            .lab, .lab_legacy => color.labToXyz(p.labOf(v), profile.pcs_white),
        };
    }

    pub fn labOf(p: Pcs, v: Values) color.Lab {
        return switch (p) {
            .lab => .{ .l = v[0] * 100, .a = v[1] * 255 - 128, .b = v[2] * 255 - 128 },
            else => .{ .l = v[0] * 65535 / 65280 * 100, .a = v[1] * 65535 / 256 - 128, .b = v[2] * 65535 / 256 - 128 },
        };
    }
};

/// ICC version 4's perceptual reference medium: its black, which a v4 perceptual table expects
/// for the darkest a picture holds.
pub const perceptual_black: color.Xyz = .{ 0.00336, 0.0034731, 0.00287 };

/// A profile's way to a device: from the connection space (D50, relative to the medium's
/// white) to the device's values, and back, for its black point.
pub const Output = struct {
    /// 3 (RGB) or 4 (CMYK).
    channels: u8,
    to_device: Lut,
    to_pcs: Pcs,
    /// The same intent's way back (or the colorimetric one), when the profile has it.
    from_device: ?Lut = null,
    from_pcs: Pcs = .lab,
    /// The table used is a version 4 perceptual one, made for `perceptual_black`.
    perceptual_v4: bool = false,

    /// The device values of `xyz`.
    pub fn device(o: Output, xyz: color.Xyz) Values {
        return o.to_device.eval(o.to_pcs.encode(xyz));
    }

    /// The light (Y, D50 white 1) the darkest of the pictures should land on: a v4 perceptual
    /// table's reference black, or the darkest the device prints read back through the profile
    /// (0 without a way back). Black point compensation scales the light to it.
    pub fn blackLight(o: Output) f64 {
        if (o.perceptual_v4) return perceptual_black[1];
        const back = o.from_device orelse return 0;
        const xyz = o.from_pcs.decode(back.eval(o.device(.{ 0, 0, 0 })));
        return std.math.clamp(xyz[1], 0, 0.5);
    }
};

test {
    _ = @import("tests/lut_test.zig");
}
