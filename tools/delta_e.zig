//! Compares two pictures of the same size (binary PPM, 8 or 16 bits, sRGB-encoded): the ΔE 2000
//! between each pair of pixels (mean, median, 95th percentile) and the mean difference in
//! lightness L* (first minus second), which tells a plain brightness gap from a colour one.
//!
//! Usage: delta-e A.ppm B.ppm

const std = @import("std");
const core = @import("bz_core");

const Ppm = struct {
    width: usize,
    height: usize,
    /// 0 to 1, RGB.
    samples: []f32,
};

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [1024]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buf);
    const out = &stdout.interface;
    defer out.flush() catch {};
    if (args.len != 3) {
        try out.writeAll("Usage: delta-e A.ppm B.ppm\n");
        return 2;
    }
    const a = try read(gpa, io, args[1]);
    defer gpa.free(a.samples);
    const b = try read(gpa, io, args[2]);
    defer gpa.free(b.samples);
    if (a.width != b.width or a.height != b.height) {
        try out.print("sizes differ: {d} × {d} and {d} × {d}\n", .{ a.width, a.height, b.width, b.height });
        return 1;
    }
    const n = a.width * a.height;
    const des = try gpa.alloc(f32, n);
    defer gpa.free(des);
    const to_xyz = core.color.Primaries.srgb.rgbToXyz().?;
    const white = core.color.xyzOf(core.color.illuminant.d65, 1);
    var sum: f64 = 0;
    var dl: f64 = 0;
    for (0..n) |i| {
        const la = lab(to_xyz, white, a.samples[i * 3 ..][0..3]);
        const lb = lab(to_xyz, white, b.samples[i * 3 ..][0..3]);
        const de = core.color.deltaE2000(la, lb);
        des[i] = @floatCast(de);
        sum += de;
        dl += la.l - lb.l;
    }
    std.mem.sort(f32, des, {}, std.sort.asc(f32));
    const nf: f64 = @floatFromInt(n);
    try out.print("{d} pixels: ΔE 2000 mean {d:.2}, median {d:.2}, 95th percentile {d:.2}; mean L* difference {d:.2}\n", .{ n, sum / nf, des[n / 2], des[n * 95 / 100], dl / nf });
    return 0;
}

fn lab(to_xyz: core.Mat3, white: core.color.Xyz, rgb: *const [3]f32) core.color.Lab {
    const encoded: core.Pixel = .{ rgb[0], rgb[1], rgb[2], 0 };
    const lin: [4]f32 = core.transfer.srgbDecode(encoded);
    return core.color.xyzToLab(to_xyz.apply(.{ lin[0], lin[1], lin[2] }), white);
}

fn read(gpa: std.mem.Allocator, io: std.Io, path: []const u8) !Ppm {
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited64(core.limits.max_file_size));
    defer gpa.free(bytes);
    if (bytes.len < 2 or bytes[0] != 'P' or bytes[1] != '6') return error.NotPpm;
    var pos: usize = 2;
    var values: [3]usize = undefined;
    for (&values) |*v| {
        while (true) {
            while (std.ascii.isWhitespace(bytes[pos])) pos += 1;
            if (bytes[pos] != '#') break;
            while (bytes[pos] != '\n') pos += 1;
        }
        const begin = pos;
        while (std.ascii.isDigit(bytes[pos])) pos += 1;
        v.* = try std.fmt.parseInt(usize, bytes[begin..pos], 10);
    }
    pos += 1;
    const count = values[0] * values[1] * 3;
    const samples = try gpa.alloc(f32, count);
    errdefer gpa.free(samples);
    const wide = values[2] > 255;
    const scale: f32 = @floatFromInt(values[2]);
    for (samples, 0..) |*s, i| {
        const v: f32 = if (wide) @floatFromInt(std.mem.readInt(u16, bytes[pos + i * 2 ..][0..2], .big)) else @floatFromInt(bytes[pos + i]);
        s.* = v / scale;
    }
    return .{ .width = values[0], .height = values[1], .samples = samples };
}
