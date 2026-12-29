//! Reads JPEG files with Bayerz's reader and says how long it takes; with `--out FILE` writes
//! the (last) picture as a PPM, to compare with another decoder's (`djpeg -ppm`).

const std = @import("std");
const raw = @import("bz_raw");

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var scale: raw.jpeg.Scale = .full;
    var out: ?[]const u8 = null;
    var failed = false;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--scale") and i + 1 < args.len) {
            i += 1;
            scale = std.meta.stringToEnum(raw.jpeg.Scale, args[i]) orelse return 2;
            continue;
        }
        if (std.mem.eql(u8, args[i], "--out") and i + 1 < args.len) {
            i += 1;
            out = args[i];
            continue;
        }
        const bytes = try std.Io.Dir.cwd().readFileAlloc(io, args[i], gpa, .limited(1 << 30));
        defer gpa.free(bytes);
        const start = std.Io.Clock.awake.now(io);
        var p = raw.jpeg.decode(gpa, bytes, scale) catch |err| {
            std.debug.print("{s}: {t}\n", .{ args[i], err });
            failed = true;
            continue;
        };
        defer p.deinit(gpa);
        const took = start.durationTo(std.Io.Clock.awake.now(io)).toNanoseconds();
        std.debug.print("{s}: {d} x {d}, {d:.1} ms\n", .{ args[i], p.width, p.height, @as(f64, @floatFromInt(took)) / 1e6 });
        if (out) |path| {
            const f = try std.Io.Dir.cwd().createFile(io, path, .{});
            defer f.close(io);
            var buf: [4096]u8 = undefined;
            var w = f.writer(io, &buf);
            try w.interface.print("P6\n{d} {d}\n255\n", .{ p.width, p.height });
            try w.interface.writeAll(p.pixels);
            try w.interface.flush();
        }
    }
    return @intFromBool(failed);
}
