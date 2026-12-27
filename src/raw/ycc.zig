//! The cameras' small raws: not photosites but pixels, the brightness of each and two colours that
//! two or four of them share. Here the shared ones go to every pixel, then all become red, green and
//! blue as the maker's `Convert` says.

const std = @import("std");
const core = @import("bz_core");
const ljpeg = @import("ljpeg.zig");
const Sampling = ljpeg.Sampling;

/// A picture being made, three values a pixel: brightness and two colours, then red, green, blue.
pub const Picture = struct {
    width: u32,
    height: u32,
    sampling: Sampling,
    /// `width * height * 3`; both sides whole units.
    pixels: []u16,

    /// Lays units (as `ljpeg.Units` gives them) side by side, the first's corner at pixel
    /// (`x`, `y`). What falls outside is left out.
    pub fn put(p: Picture, units: []const u16, x: usize, y: usize) void {
        std.debug.assert(x % 2 == 0 and y % p.sampling.rows() == 0);
        if (y >= p.height or x >= p.width) return;
        switch (p.sampling) {
            .full => unreachable,
            inline else => |s| {
                const n = comptime s.unit();
                const stride = @as(usize, p.width) * 3;
                const at = y * stride + x * 3;
                const count = @min(units.len / n, (p.width - x) / 2);
                for (0..count) |k| {
                    const u = units[k * n ..][0..n];
                    const o = p.pixels[at + k * 6 ..][0..6];
                    o[0] = u[0];
                    o[1] = u[n - 2];
                    o[2] = u[n - 1];
                    o[3] = u[1];
                    if (s == .quarter) {
                        p.pixels[at + stride + k * 6] = u[2];
                        p.pixels[at + stride + k * 6 + 3] = u[3];
                    }
                }
            },
        }
    }

    /// Gives every pixel its colours, then makes it red, green and blue with
    /// `convert.rgb(brightness, colour, colour)`. The shared colours are those of a unit's first
    /// pixel; between two units, their mean.
    pub fn finish(p: Picture, io: std.Io, convert: anytype) error{Canceled}!void {
        const Job = struct {
            p: Picture,
            convert: @TypeOf(convert),

            fn down(job: *const @This(), begin: usize, end: usize) void {
                const stride = @as(usize, job.p.width) * 3;
                for (begin..end) |k| {
                    const y = 2 * k + 1;
                    const row = job.p.pixels[y * stride ..][0..stride];
                    const above = job.p.pixels[(y - 1) * stride ..][0..stride];
                    const below = if (y + 1 < job.p.height) job.p.pixels[(y + 1) * stride ..][0..stride] else above;
                    var x: usize = 0;
                    while (x < stride) : (x += 6) {
                        row[x + 1] = mean(above[x + 1], below[x + 1]);
                        row[x + 2] = mean(above[x + 2], below[x + 2]);
                    }
                }
            }

            fn across(job: *const @This(), begin: usize, end: usize) void {
                const stride = @as(usize, job.p.width) * 3;
                for (begin..end) |y| {
                    const row = job.p.pixels[y * stride ..][0..stride];
                    var x: usize = 0;
                    while (x < stride) : (x += 6) {
                        const a = row[x + 1 ..][0..2].*;
                        const b = if (x + 6 < stride) row[x + 7 ..][0..2].* else a;
                        row[x..][0..3].* = job.convert.rgb(row[x], a[0], a[1]);
                        row[x + 3 ..][0..3].* = job.convert.rgb(row[x + 3], mean(a[0], b[0]), mean(a[1], b[1]));
                    }
                }
            }
        };
        const job: Job = .{ .p = p, .convert = convert };
        const grain = core.parallel.suggestGrain(core.parallel.cpuCount(), p.height, 16);
        if (p.sampling == .quarter) try core.parallel.forRange(io, p.height / 2, grain, &job, Job.down);
        try core.parallel.forRange(io, p.height, grain, &job, Job.across);
    }
};

inline fn mean(a: u16, b: u16) u16 {
    return @intCast((@as(u32, a) + b + 1) >> 1);
}

/// `v` as a sample: none below 0 or above what 16 bits hold.
pub inline fn sample(v: i32) u16 {
    return @intCast(std.math.clamp(v, 0, 0xFFFF));
}

test {
    _ = @import("tests/ycc_test.zig");
}
