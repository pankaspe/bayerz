//! A picture encoded in Rec. 2020 (what AgX gives through `output` for that space) turned into
//! the values of a device a profile of lookup tables describes, CMYK or RGB, through a cube of
//! samples read by trilinear interpolation. The cube is built once from the profile's way to
//! the device, with black point compensation: the picture's black lands on the darkest the
//! device gives, white stays the medium's white. The last lane carries black for CMYK.

const std = @import("std");
const core = @import("bz_core");
const Pixel = core.Pixel;
const simd = core.simd;

/// Samples along each axis.
pub const points = 33;
pub const len = points * points * points;
pub const Table = [len]Pixel;

/// The cube of `o` into `t`: point (r, g, b) at `(r · points + g) · points + b`.
pub fn build(io: std.Io, o: *const core.lut.Output, t: *Table) std.Io.Cancelable!void {
    const job: Job = .{ .o = o, .t = t, .black = o.blackLight(), .space = core.profile.Builtin.rec2020.rgb() };
    try core.parallel.forRange(io, points * points, 16, &job, Job.rows);
}

const Job = struct {
    o: *const core.lut.Output,
    t: *Table,
    black: f64,
    space: core.profile.Rgb,

    fn rows(j: *const Job, begin: usize, end: usize) void {
        const last: f64 = points - 1;
        for (begin..end) |row| {
            const e = [2]f64{ @as(f64, @floatFromInt(row / points)) / last, @as(f64, @floatFromInt(row % points)) / last };
            const lr = j.space.curves[0].decode(e[0]);
            const lg = j.space.curves[1].decode(e[1]);
            for (0..points) |b| {
                const lb = j.space.curves[2].decode(@as(f64, @floatFromInt(b)) / last);
                const xyz = j.space.colorants.apply(.{ lr, lg, lb });
                var shifted: core.color.Xyz = undefined;
                for (&shifted, xyz, core.profile.pcs_white) |*s, v, w| s.* = v * (1 - j.black) + j.black * w;
                const d = j.o.device(shifted);
                j.t[row * points + b] = .{ @floatCast(d[0]), @floatCast(d[1]), @floatCast(d[2]), @floatCast(if (j.o.channels == 4) d[3] else 0) };
            }
        }
    }
};

/// `p` (Rec. 2020 encoded, clamped to [0, 1]) as the device's values from the cube in `t.v` (a
/// slice wrapper on the CPU, a storage buffer on the GPU).
pub inline fn apply(p: Pixel, t: anytype) Pixel {
    const at = simd.clamp(p, 0, 1) * simd.splat(points - 1);
    var i: [3]u32 = undefined;
    var f: [3]f32 = undefined;
    inline for (0..3) |c| {
        var k: u32 = @intFromFloat(at[c]);
        if (k > points - 2) k = points - 2;
        i[c] = k;
        f[c] = at[c] - @as(f32, @floatFromInt(k));
    }
    const base = (i[0] * points + i[1]) * points + i[2];
    const r0 = mix(t.v[base], t.v[base + 1], f[2]);
    const r1 = mix(t.v[base + points], t.v[base + points + 1], f[2]);
    const r2 = mix(t.v[base + points * points], t.v[base + points * points + 1], f[2]);
    const r3 = mix(t.v[base + points * points + points], t.v[base + points * points + points + 1], f[2]);
    return mix(mix(r0, r1, f[1]), mix(r2, r3, f[1]), f[0]);
}

inline fn mix(a: Pixel, b: Pixel, f: f32) Pixel {
    return a + (b - a) * simd.splat(f);
}

/// `apply` on every pixel of `image`, in place.
pub fn applyImage(io: std.Io, image: core.Image, t: *const Table) std.Io.Cancelable!void {
    const job: Applied = .{ .image = image, .table = .{ .v = t } };
    const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), image.height, 16);
    try core.parallel.forRange(io, image.height, grain, &job, Applied.band);
}

const Applied = struct {
    image: core.Image,
    table: struct { v: []const Pixel },

    fn band(j: *const Applied, begin: usize, end: usize) void {
        for (begin..end) |y| {
            for (j.image.row(@intCast(y))) |*p| p.* = apply(p.*, j.table);
        }
    }
};

/// What the GPU entry point receives: one invocation per pixel.
pub const Push = extern struct { count: u32 };

test {
    _ = @import("tests/cube_test.zig");
}
